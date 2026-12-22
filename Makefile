flake-switch-box:
	sudo nixos-rebuild switch --flake ./machines/box

flake-boot-box:
	sudo nixos-rebuild boot --flake ./machines/box

flake-update-switch-box:
	nix flake update --flake ./machines/box
	sudo nixos-rebuild switch --flake ./machines/box

flake-update-boot-box:
	nix flake update --flake ./machines/box
	sudo nixos-rebuild boot --flake ./machines/box

deploy-all: deploy-server deploy-router-home deploy-router

RSYNC = rsync --exclude={'.git','flake*','*oddin*','*.tmp.md','/private'} --delete-excluded --delete

# $(1) = host, $(2) = switch | boot. Lists what would change on the host and asks first.
# Builds from the nixpkgs the host already runs: root's channel is older than what
# autoUpgrade built, so a plain rebuild downgrades. Package updates stay with autoUpgrade.
define deploy
	$(RSYNC) -rlnc --out-format='%o %n' . root@$(1):/etc/nixos
	@read -p "Deploy to $(1)? [y/N] " a && [ "$$a" = y ]
	$(RSYNC) -avh . root@$(1):/etc/nixos
	ssh root@$(1) 'ln -sf /etc/nixos/machines/$(1)/configuration.nix /etc/nixos/ && \
v=$$(nixos-version | cut -d" " -f1) && \
nixos-rebuild $(2) -I nixpkgs=https://releases.nixos.org/nixos/$$(echo $$v | cut -d. -f1,2)/nixos-$$v/nixexprs.tar.xz'
endef

deploy-server:
	$(call deploy,server,switch)

deploy-router:
	$(call deploy,router,boot)

deploy-router-home:
	$(call deploy,router-home,boot)

flake-switch-MacBook-Air:
	nix flake update --flake ./machines/MacBook-Air
	nix develop ./machines/MacBook-Air --command apply-nix-darwin-configuration

deploy-shelly-pracovna:
	./shelly/deploy.sh

deploy-shelly-zaluzie:
	./shelly/zaluzia-doraz.sh

set-shelly-auth:
	./shelly/set-auth.sh

# name=<x> edits secrets/<x>.age, name=private/<x> the private repo's.
edit-secret:
	cd $(if $(findstring /,$(name)),$(dir $(name)),secrets) && nix run github:ryantm/agenix/0.15.0 -- -e $(notdir $(name)).age -i ~/.ssh/id_ed25519

# words=<n> (default 6, ~77 bits), EFF wordlist.
passphrase:
	nix-shell -p diceware --run 'diceware -n $(or $(words),6) -d - --no-caps'

rekey-secrets:
	for d in secrets private; do [ ! -d $$d ] || (cd $$d && nix run github:ryantm/agenix/0.15.0 -- --rekey -i ~/.ssh/id_ed25519) || exit 1; done
