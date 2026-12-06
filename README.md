# ASP.NET Core + SvelteKit templates

A `dotnet new` project template that creates a solution with:

- an ASP.NET Core server (`MyApp.Server` by default), and
- a SvelteKit single-page client (`MyApp.Client` by default).

The client is wired for SPA mode (`adapter-static` with a `200.html` fallback, `ssr = false`),
the server serves it with `MapFallbackToFile("200.html")`, and development uses
`Microsoft.AspNetCore.SpaProxy` to launch Vite and proxy `/weatherforecast` to the API.

The two projects are siblings, so the client stays visible in Visual Studio and Rider.

## Install

```bash
dotnet new install Adv76.AspNetCoreSvelteKit.Templates
```

For local development:

```bash
dotnet pack src/Adv76.AspNetCoreSvelteKit.Templates -c Release -o artifacts
dotnet new install artifacts/Adv76.AspNetCoreSvelteKit.Templates.0.1.0.nupkg
```

## Create a project

```bash
dotnet new aspnetcore-sv -n MyApp -o MyApp
```

The template copies a bundled, known-good SvelteKit scaffold and then tries to refresh it
from the latest `sv create`. The refresh is a post-creation action, so the CLI asks the
`--allow-scripts` question. Choose one of these in scripts and CI:

```bash
# refresh the client from the latest sv create
dotnet new aspnetcore-sv -n MyApp -o MyApp --allow-scripts yes

# keep the bundled scaffold and never run node/npx
dotnet new aspnetcore-sv -n MyApp -o MyApp --no-scaffold-client
```

`--no-scaffold-client` also skips the post action, so it does not prompt and exits with `0`.
`--allow-scripts no` is supported too, but the CLI reports that the post action was not
allowed and exits with code `105` even though the project was created.

If the refresh cannot run (offline, no Node, `sv` changed its flags, or the patch does not
match the new scaffold), the bundled scaffold is left untouched. The refresh is atomic: it
builds a new client in `.template/client-new` and only swaps it in after a successful
`<package manager> run build`.

The refresh copies every template-owned client file over the fresh scaffold, then merges
the fresh `package.json` (latest dependency versions and scripts) with the template's
scripts and dependencies. It validates the JavaScript/TypeScript configuration before the
swap: a JavaScript project must keep `jsconfig.json` pointing at `vite.config.js`, and a
TypeScript project must keep `tsconfig.json` pointing at `vite.config.ts`.

> Without `--allow-scripts yes|no` and without `--no-scaffold-client`, `dotnet new` prompts.
> In a non-interactive CI job with no stdin, that prompt waits for input forever. Always pass
> `--allow-scripts yes`, `--allow-scripts no`, or `--no-scaffold-client` in CI.

## Options

| Option | Short | Default | Description |
| --- | --- | --- | --- |
| `--naming` | | `server-client` | `server-client`, `server-client-nodot`, `api-ui`, `api-ui-nodot`, `custom` |
| `--server-name` | `-sn` | preset | Override the server project name |
| `--client-name` | `-cn` | preset | Override the client project name |
| `--framework` | `-f` | `net10.0` | `net8.0`, `net9.0`, `net10.0`, `net11.0` |
| `--typescript` | `-ts` | off | Use TypeScript instead of JavaScript |
| `--tailwind` | `-tw` | off | Add Tailwind CSS |
| `--controllers` | `-c` | off | Use MVC controllers instead of minimal APIs |
| `--no-https` | | off | Configure the app for HTTP only |
| `--package-manager` | `-pm` | `npm` | `npm`, `pnpm`, `yarn`, `bun` |
| `--spa-port` | `-sp` | generated | Vite dev server port (50000-62000) |
| `--no-scaffold-client` | | off | Skip the `sv create` refresh |

Target frameworks:

| Framework | Status |
| --- | --- |
| `net10.0` (default) | LTS |
| `net11.0` | STS; requires the .NET 11 SDK |
| `net9.0` | Out of support |
| `net8.0` | Out of support; uses Swashbuckle for OpenAPI |

The server's `Microsoft.AspNetCore.OpenApi` and `Microsoft.AspNetCore.SpaProxy` versions are
taken from the installed SDK's `Microsoft.AspNetCore.App` targeting pack, so ASP.NET Core
patch releases do not require a template update. On `net8.0`, the template uses
`Swashbuckle.AspNetCore` instead of the built-in OpenAPI generator: the document is at
`/openapi/v1.json` and the UI is at `/swagger`.

Naming presets:

| Preset | Server | Client |
| --- | --- | --- |
| `server-client` (default) | `MyApp.Server` | `MyApp.Client` |
| `server-client-nodot` | `MyAppServer` | `MyAppClient` |
| `api-ui` | `MyApp.Api` | `MyApp.UI` |
| `api-ui-nodot` | `MyAppApi` | `MyAppUI` |
| `custom` | `--server-name` | `--client-name` |

Explicit names override the preset. When only one name is supplied, the other project
still comes from `--naming`. Selecting `--naming custom` makes both names required, and
empty names are rejected. Surrounding whitespace is trimmed before the names are used; a
name that is only whitespace falls back to `.Server` / `.Client`.
The client's npm package name is the client project name in kebab case, so
`BankFrontend` becomes `bank-frontend` and `MyApp.UI` becomes `my-app-ui`.

Examples:

```bash
dotnet new aspnetcore-sv -n MyApp --typescript -tw --controllers --package-manager pnpm
dotnet new aspnetcore-sv -n MyApp --naming api-ui-nodot --no-https
dotnet new aspnetcore-sv -n Bank --server-name BankServer --client-name BankFrontend
dotnet new aspnetcore-sv -n Bank --naming custom --server-name BankServer --client-name BankFrontend
dotnet new aspnetcore-sv -n MyApp --spa-port 5173 --allow-scripts yes
dotnet new aspnetcore-sv -n MyApp -f net8.0 --no-scaffold-client
```

## Development

`dotnet run` (or F5 in Visual Studio) starts the server. `Microsoft.AspNetCore.SpaProxy`
runs the client's `dev` script, and Vite proxies `/weatherforecast` to the ASP.NET Core
server. The Vite port is generated when `--spa-port` is omitted and `strictPort` is enabled.

```bash
cd MyApp
dotnet run --project MyApp.Server
```

## Publish

```bash
dotnet publish MyApp.Server -c Release -o out
```

The `.esproj` runs the client build during publish and exposes `build/**` as static web
assets, so `out/wwwroot` contains `200.html` and `_app/**`. The server serves the SPA and
falls back to `200.html` for client-side routes.

## Visual Studio and Rider

Visual Studio and Rider do not run run-script post-creation actions. They create their own
solution and add the projects from the template's `primaryOutputs`; the client uses the
bundled scaffold. Run the client's package manager once (or build the solution) to install
`node_modules`.

Rider 2026.3+ reads `.template.config/rider.host.json`; Visual Studio reads
`.template.config/ide.host.json`. The host files provide the option labels, friendly
choice names, and hide the internal validation parameters. The labels and choice names
also live in `template.json`, so builds that ignore host files still show readable names.
The `.sln` file is only generated for the `dotnet new` CLI, because both IDEs create the
solution themselves.

## Repository layout

```text
src/Adv76.AspNetCoreSvelteKit.Templates/
  templates/aspnetcore-sv/          template content
    .template.config/               template.json and host files
    TemplateServer/                 ASP.NET Core project
    TemplateClient/                 bundled SvelteKit project
    solution/                       .sln source (CLI only)
    scripts/refresh-client.mjs      optional sv create refresh
tests/run-tests.sh                  integration checks
```

## Building and testing

```bash
# build the template package
dotnet pack src/Adv76.AspNetCoreSvelteKit.Templates -c Release -o artifacts

# structural checks (installs the packed template into a temporary hive)
./tests/run-tests.sh

# structural checks plus npm install, publish, and a runtime smoke test
./tests/run-tests.sh --full
```

The refresh script is copied to `.template/refresh-client.mjs` in generated projects when
the refresh is enabled, and removes itself after a successful refresh.

## Releasing

Push a `v*` tag to publish that version to NuGet.org and create a GitHub release:

```bash
git tag v0.2.0
git push origin v0.2.0
```

The workflow only runs for tag pushes. The leading `v` is stripped and used as the package
version. For the assembly metadata, `AssemblyVersion` is `MAJOR.MINOR.PATCH` and
`FileVersion` appends the UTC two-digit year and `MMDD`, so the tag remains the source of
truth and the csproj version is not changed.

Publishing uses [NuGet Trusted Publishing](https://learn.microsoft.com/nuget/nuget-org/trusted-publishing)
instead of a long-lived API key. The workflow requests a short-lived key with
`NuGet/login@v1`, so it needs:

- A trusted publishing policy on nuget.org with repository owner `adv76`, repository
  `aspnetcore-sveltekit`, workflow file `release.yml` (file name only), and environment
  `release`.
- A `NUGET_USER` secret containing the nuget.org profile name (not the email address). It
  can be a repository or `release` environment secret. No `NUGET_API_KEY` secret is needed.

The `release` environment can also use GitHub protection rules such as required reviewers.

The workflow requests the key immediately before publishing because the key expires after
one hour.
