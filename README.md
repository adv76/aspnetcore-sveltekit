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

> Without `--allow-scripts yes|no` and without `--no-scaffold-client`, `dotnet new` prompts.
> In a non-interactive CI job with no stdin, that prompt waits for input forever. Always pass
> `--allow-scripts yes`, `--allow-scripts no`, or `--no-scaffold-client` in CI.

## Options

| Option | Short | Default | Description |
| --- | --- | --- | --- |
| `--naming` | | `server-client` | `server-client`, `server-client-nodot`, `api-web`, `api-web-nodot` |
| `--typescript` | `-ts` | off | Use TypeScript instead of JavaScript |
| `--tailwind` | `-ta` | off | Add Tailwind CSS |
| `--controllers` | `-c` | off | Use MVC controllers instead of minimal APIs |
| `--no-https` | | off | Configure the app for HTTP only |
| `--package-manager` | `-pm` | `npm` | `npm`, `pnpm`, `yarn`, `bun` |
| `--spa-port` | `-sp` | generated | Vite dev server port (50000-62000) |
| `--slnx` | `-s` | off | Create a `.slnx` solution instead of `.sln` |
| `--no-scaffold-client` | | off | Skip the `sv create` refresh |

Naming presets:

| Preset | Server | Client |
| --- | --- | --- |
| `server-client` | `MyApp.Server` | `MyApp.Client` |
| `server-client-nodot` | `MyAppServer` | `MyAppClient` |
| `api-web` | `MyApp.Api` | `MyApp.Web` |
| `api-web-nodot` | `MyAppApi` | `MyAppWeb` |

Examples:

```bash
dotnet new aspnetcore-sv -n MyApp --typescript --tailwind --controllers --package-manager pnpm
dotnet new aspnetcore-sv -n MyApp --naming api-web-nodot --no-https --slnx
dotnet new aspnetcore-sv -n MyApp --spa-port 5173 --allow-scripts yes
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

Rider reads `.template.config/rider.host.json`; Visual Studio reads
`.template.config/ide.host.json`. The `.sln`/`.slnx` file is only generated for the
`dotnet new` CLI, because both IDEs create the solution themselves.

## Repository layout

```text
src/Adv76.AspNetCoreSvelteKit.Templates/
  templates/aspnetcore-sv/          template content
    .template.config/               template.json and host files
    SvelteKitApp.Server/            ASP.NET Core project
    SvelteKitApp.Client/            bundled SvelteKit project
    solution/                       .sln / .slnx sources (CLI only)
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
