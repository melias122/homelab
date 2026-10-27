#!/usr/bin/env python3
"""Daily Tatra banka PDF statements (mailed by vypisy@tatrabanka.sk) -> Firefly III.

Each statement is parsed into the same rows as the camt.053 imports, so the category
rules keep working, and imported with the data importer's CSV flow. Nothing is imported
unless the statement balances (opening + entries = closing, SPOLU DB/CR) and its opening
equals the Firefly balance the day before, so a missed or doubled statement stops the run.
Processed mails get the Gmail label "firefly".

The PDF has no MCC and prints card places as "<city> <merchant>"; both come from earlier
camt imports where Firefly already knows the merchant ("BILLA 123 (<CITY>)" + MCC 5411).

  tatra-statements.py --pdf stmt.pdf --pdf-password-file pw    # print the rows, touch nothing
"""
import argparse
import csv
import datetime
import email
import hashlib
import imaplib
import json
import re
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
from collections import Counter, defaultdict
from decimal import Decimal
from email.header import decode_header, make_header
from pathlib import Path

import pdfplumber
from pdfminer.encodingdb import EncodingDB

COLUMNS = ['date', 'amount', 'currency', 'foreign_amount', 'foreign_currency', 'account_iban',
           'opposing_name', 'opposing_iban', 'description', 'external_id', 'reference', 'tags', 'notes']
AMOUNT = r'\d{1,3}(?:,\d{3})*\.\d\d'
ENTRY = re.compile(rf'^(\d\d)\.(\d\d)\.(\d{{4}}) (.+?) ({AMOUNT})(-?)$')
SENDER = 'vypisy@tatrabanka.sk'
LABEL = 'firefly'


# Statements up to 04/2023 use a cp1250 font without a unicode map: pdfminer prints its high
# bytes as StandardEncoding glyphs or "(cid:N)" ("Osobn(cid:253) œŁet" = "Osobný účet").
OLD_FONT = str.maketrans({chr(u) if isinstance(u, int) else u: bytes([c]).decode('cp1250', 'replace')
                          for c, u in EncodingDB.std2unicode.items() if c >= 0x80})


def decode(text):
    if '(cid:' not in text:
        return text
    return re.sub(r'\(cid:(\d+)\)', lambda m: bytes([int(m[1])]).decode('cp1250', 'replace'), text.translate(OLD_FONT))


def num(s, minus=''):
    value = Decimal(s.replace(',', ''))
    return -value if minus else value


def fields(lines):
    """'Key: value' lines of an entry block; the name under Príjemca/Platiteľ is the counterparty."""
    out = {}
    for i, line in enumerate(lines):
        if m := re.match(r'^(Príjemca|Platiteľ): ?(\S+)$', line):
            out['iban'] = m[2]
            if i + 1 < len(lines) and ':' not in lines[i + 1]:
                out['name'] = lines[i + 1]
        elif m := re.match(r'^([^:]{3,40}?): ?(.*)$', line):
            out.setdefault(m[1], m[2].strip())
    return out


def content(pages):
    """Statement body of every page: between the column header and the page footer."""
    body = []
    for text in pages:
        lines = text.splitlines()
        if 'Dátum sprac. Popis Dátum zúčt. Suma' not in lines:
            continue
        start = lines.index('Dátum sprac. Popis Dátum zúčt. Suma') + 2
        end = next(i for i, l in enumerate(lines) if re.match(r'^Mena \w+ Výpis číslo: \d+ Strana: \d+$', l))
        # The page's closing rule would cut an entry that continues on the next page.
        if lines[end - 1].startswith('-----'):
            end -= 1
        body += lines[start:end]
    return body


class Places:
    """Card places as Firefly knows them from camt imports: "<city> <merchant>" -> merchant, city, MCC."""

    def __init__(self, withdrawals=()):
        self.exact, self.cities, mccs = {}, set(), defaultdict(Counter)
        for s in withdrawals:
            if not (m := re.match(r'^(.+) \((.+)\)$', s['description'] or '')):
                continue
            merchant, city = m[1], m[2]
            mcc = re.search(r'MCC (\d{4})', s['notes'] or '')
            self.cities.add(city.upper())
            mccs[(merchant.upper(), city.upper())][mcc[1] if mcc else ''] += 1
            self.exact.setdefault(f'{city} {merchant}'.upper(), (merchant, city))
        self.mcc = {k: c.most_common(1)[0][0] for k, c in mccs.items()}

    def split(self, place):
        known = self.exact.get(place.upper())
        if not known:
            city = max((c for c in self.cities if place.upper().startswith(c + ' ')), key=len, default=None)
            known = (place[len(city) + 1:], place[:len(city)]) if city else (place, '')
        return known[0], known[1], self.mcc.get((known[0].upper(), known[1].upper()), '')


def row(iban, date, popis, amount, lines, places):
    f = fields(lines)
    r = dict.fromkeys(COLUMNS, '')
    r.update(date=date.isoformat(), amount=str(amount), currency='EUR', account_iban=iban, notes=popis,
             external_id='pdf-' + hashlib.sha1('\n'.join([date.isoformat(), popis, str(amount), *lines]).encode())
             .hexdigest()[:16])

    if 'Číslo karty' in f:
        card, holder = re.match(r'^\S*?(\d{4}) Držiteľ: (.+)$', f['Číslo karty']).groups()
        r['tags'] = holder.title()
        notes = [popis]
        if place := f.get('Miesto platby') or f.get('Miesto platby/výberu'):  # the latter abroad
            merchant, city, mcc = places.split(place)
            r['opposing_name'] = merchant
            r['description'] = f'{merchant} ({city})' if city else merchant
            notes.append(mcc and f'MCC {mcc}')
        else:
            # "Poplatok: Mesačný poplatok 2026/10 Suma: 1.00- EUR"
            r['description'] = re.sub(r' Suma: .*$', '', f.get('Poplatok', popis))
        notes.append(f'karta {card}')
        if m := re.match(r'^(\d\d)\.(\d\d)\.(\d\d) Čas: (\d\d:\d\d)', f.get('Dátum', '')):
            notes.append(f'nákup 20{m[3]}-{m[2]}-{m[1]} {m[4]}')
        # Abroad: "Orig. suma: 100.00- CZK Kurz: 25.0000", while the Dátum line has the EUR amount.
        if m := (re.match(rf'^({AMOUNT})-? ([A-Z]{{3}})', f.get('Orig. suma', ''))
                 or re.search(rf'Suma: ({AMOUNT})-? ([A-Z]{{3}})$', f.get('Dátum', ''))):
            if m[2] != 'EUR':
                r['foreign_amount'], r['foreign_currency'] = m[1].replace(',', ''), m[2]
        r['notes'] = ' | '.join(n for n in notes if n)
    else:
        r['opposing_name'] = f.get('name', '')
        r['opposing_iban'] = f.get('iban', '')
        r['description'] = f.get('Detail') or popis
        # Slovak transfers carry VS/SS/KS as the payer's reference ("/VS1234/SS/KS").
        reference = f.get('Referencia platiteľa', '')
        r['reference'] = reference if re.search(r'\d', reference) else ''
        # Loan entries ("SPLATKA ISTINY", Detail "LD0000000000"): camt's shape, which the loan rules match.
        if re.match(r'^(SPLATKA|UVER|ZVYSENIE ISTINY)', popis) and (m := re.search(r'(?:LD|/VS)(\d{10})', f.get('Detail', '') + reference)):
            r['description'], r['reference'] = popis, m[1]
            # The name "Tatra banka" resolves to the own asset account "Tatra Banka": source == destination.
            r['opposing_name'] = ''
    return r


def parse(path, password, places):
    """(statement date, opening, closing, rows); exits unless the statement balances."""
    with pdfplumber.open(path, password=password) as pdf:
        pages = [decode(p.extract_text(x_tolerance=1.2) or '') for p in pdf.pages]
    head = pages[0]
    date = datetime.datetime.strptime(re.search(r'^Osobný účet \d+ Mena EUR Dátum (\S+)$', head, re.M)[1],
                                      '%d.%m.%Y').date()
    iban = re.search(r'^IBAN ((?:\S+ ){5}\S+) BIC', head, re.M)[1].replace(' ', '')

    body, entries, summary = content(pages), [], {}
    for i, line in enumerate(body):
        if m := re.match(rf'^Posledný výpis \S+ ({AMOUNT})(-?)$', line):
            summary['opening'] = num(m[1], m[2])
        elif m := re.match(rf'^(?:SPOLU )?(DB|CR): (\d+) ({AMOUNT})$', line):
            summary[m[1]] = (int(m[2]), num(m[3]))
        elif m := re.match(rf'^Zostatok na účte ku dňu vystavenia výpisu: ({AMOUNT})(-?)$', line):
            summary['closing'] = num(m[1], m[2])
        elif m := ENTRY.match(line):
            block = []
            for nxt in body[i + 1:]:
                if nxt.startswith('-----') or ENTRY.match(nxt):
                    break
                block.append(nxt)
            entries.append((datetime.date(int(m[3]), int(m[2]), int(m[1])), m[4], num(m[5], m[6]), block))

    errors = []
    if {'opening', 'closing', 'DB', 'CR'} - set(summary):
        errors.append(f'missing summary lines, found {sorted(summary)}')
    else:
        if summary['opening'] + sum(e[2] for e in entries) != summary['closing']:
            errors.append(f'opening {summary["opening"]} + entries != closing {summary["closing"]}')
        # SPOLU DB counts the 0.00 fee lines too.
        for kind, amounts in (('DB', [e[2] for e in entries if e[2] <= 0]), ('CR', [e[2] for e in entries if e[2] > 0])):
            if (len(amounts), abs(sum(amounts))) != summary[kind]:
                errors.append(f'{kind}: {len(amounts)} / {abs(sum(amounts))} vs SPOLU {summary[kind]}')
    if errors:
        sys.exit(f'{path.name}: statement does not balance, nothing imported:\n' + '\n'.join(errors))

    # Firefly rejects zero amounts (monthly "Poplatok za účet 0.00").
    rows = [row(iban, d, popis, amount, block, places) for d, popis, amount, block in entries if amount]
    return date, iban, summary['opening'], summary['closing'], rows


class Firefly:
    def __init__(self, url, token):
        self.url, self.token = url.rstrip('/') + '/api/v1', token

    def get(self, path, **params):
        req = urllib.request.Request(f'{self.url}{path}?{urllib.parse.urlencode(params)}', headers={
            'Authorization': f'Bearer {self.token}', 'Accept': 'application/vnd.api+json'})
        with urllib.request.urlopen(req, timeout=120) as resp:
            return json.load(resp)

    def all(self, path, **params):
        page, items = 1, []
        while True:
            r = self.get(path, page=page, limit=500, **params)
            items += r['data']
            if page >= r['meta']['pagination']['total_pages']:
                return items
            page += 1

    def balance(self, account_id, day):
        return Decimal(self.get(f'/accounts/{account_id}', date=day.isoformat())['data']['attributes']['current_balance'])


def mails(user, password):
    """(imap, [(statement date, message id, pdf bytes)]) for statement mails without the label, oldest first."""
    imap = imaplib.IMAP4_SSL('imap.gmail.com')
    imap.login(user, password)
    imap.select('INBOX')
    found = []
    for msg_id in imap.search(None, 'X-GM-RAW', f'"from:{SENDER} has:attachment -label:{LABEL}"')[1][0].split():
        msg = email.message_from_bytes(imap.fetch(msg_id, '(BODY.PEEK[])')[1][0][1])
        for part in msg.walk():
            name = str(make_header(decode_header(part.get_filename() or '')))
            # <client no.>_2026-10-29.pdf: sent the day after the statement date.
            if m := re.search(r'_(\d{4}-\d\d-\d\d)\.pdf$', name):
                found.append((m[1], msg_id, part.get_payload(decode=True)))
    return imap, sorted(found)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--pdf', type=Path, help='parse this file and print its rows instead of reading mail')
    ap.add_argument('--pdf-password-file', type=Path, required=True)
    ap.add_argument('--imap-user-file', type=Path)
    ap.add_argument('--imap-password-file', type=Path)
    ap.add_argument('--firefly-url')
    ap.add_argument('--token-file', type=Path)
    ap.add_argument('--import-dir', type=Path, help='IMPORT_DIR_ALLOWLIST directory of the data importer')
    ap.add_argument('--importer-config', type=Path, help='importer-csv.json')
    ap.add_argument('--artisan', nargs=2, metavar=('PHP', 'ARTISAN'))
    args = ap.parse_args()

    pdf_password = args.pdf_password_file.read_text().strip()
    api = Firefly(args.firefly_url, args.token_file.read_text().strip()) if args.firefly_url else None
    places = Places(s for t in api.all('/transactions', type='withdrawal', start='2000-01-01')
                    for s in t['attributes']['transactions']) if api else Places()

    if args.pdf:
        date, iban, opening, closing, rows = parse(args.pdf, pdf_password, places)
        print(f'{iban} {date}: opening {opening}, closing {closing}, {len(rows)} rows')
        for r in rows:
            print(f'{r["amount"]:>9} {r["description"][:45]:45} | {r["opposing_name"][:25]:25} | {r["tags"]:15} | {r["notes"]}')
        return

    accounts = {a['attributes']['iban']: a['id'] for a in api.all('/accounts', type='asset') if a['attributes']['iban']}
    imap, statements = mails(args.imap_user_file.read_text().strip(), args.imap_password_file.read_text().replace(' ', '').strip())
    for sent, msg_id, data in statements:
        with tempfile.NamedTemporaryFile(suffix='.pdf') as tmp:
            tmp.write(data)
            tmp.flush()
            date, iban, opening, closing, rows = parse(Path(tmp.name), pdf_password, places)
        account = accounts[iban]
        before, now = api.balance(account, date - datetime.timedelta(days=1)), api.balance(account, date)
        if now == closing and before == opening:
            print(f'{date}: already in Firefly')
        elif before == opening == now:
            out, config = args.import_dir / f'tatra-{date}.csv', args.import_dir / 'tatra-csv.json'
            with open(out, 'w', newline='', encoding='utf-8') as f:
                w = csv.DictWriter(f, COLUMNS)
                w.writeheader()
                w.writerows(rows)
            # The store copy is read-only; copying over a previous run's copy would fail.
            config.unlink(missing_ok=True)
            config.write_bytes(args.importer_config.read_bytes())
            try:
                # 73/76: nothing new, e.g. a rerun after a crash.
                result = subprocess.run([*args.artisan, 'importer:import', str(config), str(out)],
                                        cwd=Path(args.artisan[1]).parent)
            finally:
                out.unlink()
            if result.returncode not in (0, 73, 76):
                sys.exit(f'{date}: importer exited {result.returncode}')
            if (after := api.balance(account, date)) != closing:
                sys.exit(f'{date}: Firefly balance {after} after import, statement closing {closing}')
            print(f'{date}: imported {len(rows)} rows, balance {closing}')
        else:
            sys.exit(f'{date}: statement opening {opening} / closing {closing}, '
                     f'Firefly {before} the day before / {now} that day — missing or overlapping data, not imported')
        imap.store(msg_id, '+X-GM-LABELS', LABEL)
    imap.logout()


if __name__ == '__main__':
    main()
