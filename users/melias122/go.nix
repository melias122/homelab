{ config, pkgs, unstable, ... }:

let
  pprofbench = pkgs.writeScriptBin "pprofbench"
    ''
			#!/bin/bash
			set -ex
			go test -bench=''${1:-.} -cpuprofile=cpu.pprof -memprofile=mem.pprof -count=5
		'';

  scripts = [
    pprofbench
  ];

in {
  home.packages = with pkgs; [
    delve
    gopls
  ] ++ scripts;

  programs.go = {
    enable = true;
    package = unstable.go;
    # One shared build cache; agents otherwise each spawn their own /tmp/gocache-*.
    env.GOCACHE = "${config.xdg.cacheHome}/go-build";
  };

  home.sessionPath = [
    "$HOME/code/go/bin" # For custom go version's
    "$HOME/go/bin"
  ];
}
