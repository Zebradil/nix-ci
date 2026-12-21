# The .drv path of every attr in `attrs` (a JSON list of flake attrs), in
# order, instantiating each: one evaluation for a whole batch, so the attrs share
# everything they have in common, nixpkgs above all. An attr that throws maps to
# "" for the caller to evaluate on its own, which prints the error; an error
# tryEval cannot catch (abort, a type error) fails the whole evaluation instead.
#
# `ref` is the locked URL `nix flake metadata` reports for the checkout: a plain
# path would be fetched as `path:`, which yields other .drv paths than the
# `git+file:` that `.#attr` resolves to. Evaluate it pure, as `.#attr` is:
# nixpkgs has impurities that only an impure evaluation sees (drbd's driver
# reads `builtins.getEnv "SHELL"`), and they change the .drv paths.
{ ref, attrs }:
let
  flake = builtins.getFlake ref;
  get =
    attr:
    builtins.foldl' (set: name: set.${name}) flake (
      builtins.filter builtins.isString (builtins.split "[.]" attr)
    );
  drvPath =
    attr:
    let
      r = builtins.tryEval (get attr).drvPath;
    in
    if r.success then r.value else "";
in
# An attrset, not the list itself: `nix eval` calls the function with
# `--argstr` only on the way to an attribute.
{
  drvPaths = map drvPath (builtins.fromJSON attrs);
}
