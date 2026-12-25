{
  description = "Home server";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { nixpkgs, ... }: {
    nixosConfigurations.meteor-server = nixpkgs.lib.nixosSystem {
      modules = [ ./hosts/meteor-server/configuration.nix ];
    };
  };
}
