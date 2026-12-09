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

deploy-server:
	rsync -avh --exclude={'.git','flake*','*oddin*','/private'} --delete-excluded . root@server:/etc/nixos --delete
	ssh root@server -C "ln -sf /etc/nixos/machines/server/configuration.nix /etc/nixos && \
nixos-rebuild switch"

deploy-router:
	rsync -avh --exclude={'.git','flake*','*oddin*','/private'} --delete-excluded . root@router:/etc/nixos --delete
	ssh root@router -C "ln -sf /etc/nixos/machines/router/configuration.nix /etc/nixos/ && \
nixos-rebuild boot"

deploy-router-home:
	rsync -avh --exclude={'.git','flake*','*oddin*','/private'} --delete-excluded . root@router-home:/etc/nixos --delete
	ssh root@router-home -C "ln -sf /etc/nixos/machines/router-home/configuration.nix /etc/nixos/ && \
nixos-rebuild boot"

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
