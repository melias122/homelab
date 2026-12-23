let
  agenix = builtins.fetchTarball {
    url = "https://github.com/ryantm/agenix/archive/0.15.0.tar.gz";
    sha256 = "01dhrghwa7zw93cybvx4gnrskqk97b004nfxgsys0736823956la";
  };
in
{
  imports = [ "${agenix}/modules/age.nix" ];
}
