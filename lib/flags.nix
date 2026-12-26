# Build the shared options and the two dx subcommands independently. An
# explicit @client/@server value replaces the corresponding shared option.
{ lib }:
{
  args,
  platform,
  useBuild,
  triple,
  fullstack,
  ssg,
}:
let
  inherit (lib) optional optionals;
  web = platform == "web";
  client = args.client or { };
  server = args.server or { };
  buildType = args.buildType or "release";
  # These switches control the build contract or the event stream we read.
  reserved =
    flag:
    builtins.elem (builtins.head (lib.splitString "=" flag)) [
      "--out-dir"
      "--frozen"
      "--offline"
      "--locked"
      "--json-output"
      "--raw-json-diagnostics"
      "--session-cache-dir"
      "--client-target"
      "--package-types"
      "--ssg"
      "--fullstack"
      "--codesign"
      "--apple-team-id"
      "--apple-entitlements"
      "--device"
      "--target"
      "--platform"
      "--bundle"
      "--web"
      "--server"
      "--desktop"
      "--linux"
      "--macos"
      "--ios"
      "--android"
      "--windows"
      "--liveview"
      "@client"
      "@server"
    ];
  value =
    flag: v:
    optionals (v != null) [
      flag
      v
    ];
  # dx parses each of these strings a second time with shell_words::split.
  extra = flag: values: optional (values != [ ]) "${flag}=${lib.escapeShellArgs values}";
  targetArgs =
    {
      cargoPackage ? null,
      bin ? null,
      example ? null,
      buildProfile ? null,
      renderer ? null,
      buildNoDefaultFeatures ? false,
      buildFeatures ? [ ],
      buildAllFeatures ? false,
      cargoExtraArgs ? [ ],
      rustcExtraArgs ? [ ],
      dxFlags ? [ ],
    }:
    assert lib.assertMsg (
      bin == null || example == null
    ) "dioxus.nix: bin and example are mutually exclusive";
    assert lib.assertMsg (
      !(lib.any reserved dxFlags)
    ) "dioxus.nix: reserved dx flag; use the corresponding builder option";
    # dx always sets --verbose and discovers artifacts from Cargo's JSON.
    assert lib.assertMsg (
      !(lib.any (
        arg:
        builtins.elem (builtins.head (lib.splitString "=" arg)) [
          "-q"
          "--quiet"
          "--target"
          "--target-dir"
          "--message-format"
        ]
      ) cargoExtraArgs)
    ) "dioxus.nix: cargoExtraArgs conflicts with dx verbosity, target or artifact discovery";
    value "--package" cargoPackage
    ++ value "--bin" bin
    ++ value "--example" example
    ++ value "--profile" buildProfile
    ++ value "--renderer" renderer
    ++ optional buildNoDefaultFeatures "--no-default-features"
    ++ optional buildAllFeatures "--all-features"
    ++ lib.concatMap (value "--features") buildFeatures
    ++ extra "--cargo-args" cargoExtraArgs
    ++ extra "--rustc-args" rustcExtraArgs
    ++ dxFlags;
  shared = builtins.intersectAttrs (builtins.functionArgs targetArgs) args;
  serverTarget = web && triple != null;
  bool = flag: v: optional (v != null) "${flag}=${lib.boolToString v}";
in
assert lib.assertMsg (!(args ? clientFlags || args ? serverFlags || args ? rustTarget))
  "dioxus.nix: use client.dxFlags, server.dxFlags and target instead of clientFlags, serverFlags and rustTarget";
assert lib.assertMsg (
  web
  || (
    server == { }
    && client == { }
    && !(args ? basePath || args ? keepNames || args ? injectLoadingScripts)
  )
) "dioxus.nix: client, server and web asset options require platform = \"web\"";
{
  flags = [
    "--frozen"
    (if useBuild then "build" else "bundle")
    "--platform"
    platform
  ]
  ++ targetArgs ({ cargoPackage = args.pname; } // shared)
  ++ optional useBuild "--json-output"
  ++ optional (buildType == "release" && args.buildProfile or null == null) "--release"
  ++ optionals (!web) (value "--target" triple)
  ++ optional (fullstack == true || ssg) "--fullstack"
  ++ optionals ssg [
    "--ssg"
    "--force-sequential"
  ]
  ++ optionals web (
    bool "--debug-symbols" (args.debugSymbols or (buildType != "release"))
    ++ bool "--inject-loading-scripts" (args.injectLoadingScripts or null)
    ++ optional (args.keepNames or false) "--keep-names"
    ++ value "--base-path" (args.basePath or null)
  )
  ++ lib.concatMap (value "--package-types") (args.packageTypes or [ ]);
  overrides =
    optionals (client != { }) ([ "@client" ] ++ targetArgs client)
    ++ optionals (server != { } || serverTarget) (
      [
        "@server"
        "--server"
      ]
      ++ value "--target" triple
      ++ targetArgs (removeAttrs server [ "target" ])
    );
}
