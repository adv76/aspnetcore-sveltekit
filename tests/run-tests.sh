#!/usr/bin/env bash
# Integration checks for Adv76.AspNetCoreSvelteKit.Templates.
#
#   ./tests/run-tests.sh          structural checks (no network)
#   ./tests/run-tests.sh --full   also npm install, publish, and run the app
#
# The script packs the template, installs it into a throwaway dotnet-new hive,
# and generates projects with --no-scaffold-client so nothing touches the network
# unless --full is passed.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$ROOT/src/Adv76.AspNetCoreSvelteKit.Templates/Adv76.AspNetCoreSvelteKit.Templates.csproj"
FULL=false

for arg in "$@"; do
  case "$arg" in
    --full) FULL=true ;;
    -h|--help)
      sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/aspnetcore-sv-tests.XXXXXX")"
HIVE="$WORK/hive"
ARTIFACTS="$WORK/artifacts"
PACKAGE="$ARTIFACTS/Adv76.AspNetCoreSvelteKit.Templates.0.1.0.nupkg"

cleanup() {
  rm -rf "$WORK"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

pass() {
  echo "  ok: $*"
}

assert_file() {
  [[ -f "$1" ]] || fail "missing file: $1"
}

assert_dir() {
  [[ -d "$1" ]] || fail "missing directory: $1"
}

assert_no_file() {
  [[ ! -e "$1" ]] || fail "unexpected file: $1"
}

assert_contains() {
  grep -qF -- "$2" "$1" || fail "$(basename "$1") does not contain: $2"
}

assert_not_contains() {
  if grep -qF -- "$2" "$1"; then
    fail "$(basename "$1") unexpectedly contains: $2"
  fi
}

new_project() {
  local output="$1"
  shift

  local status=0
  dotnet new aspnetcore-sv -o "$output" --debug:custom-hive "$HIVE" "$@" \
    >"$WORK/new.log" 2>&1 || status=$?

  # 105 means "created, but the run-script post action was not allowed".
  if [[ $status -ne 0 && $status -ne 105 ]]; then
    cat "$WORK/new.log" >&2
    fail "dotnet new failed with exit code $status"
  fi
}

sdk_supports() {
  local tfm="$1" major
  major="${tfm#net}"
  major="${major%%.*}"

  dotnet --list-sdks | awk -v major="$major" '
    {
      split($1, version, ".")
      if (version[1] + 0 >= major + 0) found = 1
    }
    END { exit(found ? 0 : 1) }
  '
}

check_no_template_directives() {
  local dir="$1"
  local found

  found="$(grep -rIlE '__PM__|__PACKAGE_NAME__|SvelteKitApp|TemplateServer|TemplateClient|#if \(|#elseif|#endif' "$dir" \
    --exclude-dir=node_modules --exclude-dir=.template 2>/dev/null || true)"

  if [[ -n "$found" ]]; then
    echo "$found" >&2
    fail "template directives or placeholder names leaked into generated output"
  fi
}

check_json_files() {
  local dir="$1"

  command -v node >/dev/null 2>&1 || return 0

  while IFS= read -r file; do
    node -e "JSON.parse(require('fs').readFileSync(process.argv[1], 'utf8'))" "$file" \
      || fail "invalid JSON: $file"
  done < <(find "$dir" -name '*.json' -not -path '*/node_modules/*')
}

echo "==> Packing template"
mkdir -p "$ARTIFACTS"
dotnet pack "$PROJECT" -c Release -o "$ARTIFACTS" >"$WORK/pack.log" 2>&1 \
  || { cat "$WORK/pack.log" >&2; fail "dotnet pack failed"; }
assert_file "$PACKAGE"
pass "package created"

echo "==> Installing into temporary hive"
dotnet new install "$PACKAGE" --debug:custom-hive "$HIVE" >"$WORK/install.log" 2>&1 \
  || { cat "$WORK/install.log" >&2; fail "dotnet new install failed"; }
pass "template installed"

echo "==> Framework option"
dotnet new aspnetcore-sv --help --debug:custom-hive "$HIVE" >"$WORK/help.log" 2>&1 \
  || { cat "$WORK/help.log" >&2; fail "template help failed"; }
grep -q -- '-f, --framework' "$WORK/help.log" \
  || { cat "$WORK/help.log" >&2; fail "help does not expose -f/--framework"; }
pass "framework option is exposed as -f/--framework"

echo "==> Naming presets"
for preset in server-client server-client-nodot api-ui api-ui-nodot; do
  dir="$WORK/$preset"
  new_project "$dir" -n Contoso --no-scaffold-client --naming "$preset"

  case "$preset" in
    server-client)
      server="Contoso.Server"; client="Contoso.Client"; package="contoso-client" ;;
    server-client-nodot)
      server="ContosoServer"; client="ContosoClient"; package="contoso-client" ;;
    api-ui)
      server="Contoso.Api"; client="Contoso.UI"; package="contoso-ui" ;;
    api-ui-nodot)
      server="ContosoApi"; client="ContosoUI"; package="contoso-ui" ;;
  esac

  assert_file "$dir/$server/$server.csproj"
  assert_file "$dir/$client/$client.esproj"
  assert_file "$dir/Contoso.sln"
  assert_contains "$dir/$server/$server.csproj" "<SpaRoot>..\\$client</SpaRoot>"
  assert_contains "$dir/$server/$server.csproj" "..\\$client\\$client.esproj"
  assert_contains "$dir/Contoso.sln" "\"$server\", \"$server\\$server.csproj\""
  assert_contains "$dir/Contoso.sln" "\"$client\", \"$client\\$client.esproj\""
  assert_contains "$dir/$client/package.json" "\"name\": \"$package\""
  assert_contains "$dir/$client/package.json" '"build": "vite build"'
  assert_contains "$dir/$client/vite.config.js" "fallback: '200.html'"
  assert_contains "$dir/$client/src/routes/+layout.js" 'ssr = false'
  assert_contains "$dir/$client/src/routes/+page.svelte" "fetch('/weatherforecast')"
  assert_contains "$dir/$client/src/routes/+layout.svelte" "import './layout.css';"
  assert_no_file "$dir/.template/refresh-client.mjs"

  check_json_files "$dir"
  check_no_template_directives "$dir"
  pass "$preset"
done

echo "==> Explicit project names"
dir="$WORK/explicit"
new_project "$dir" -n Bank --no-scaffold-client \
  --server-name BankServer --client-name BankFrontend

assert_file "$dir/BankServer/BankServer.csproj"
assert_file "$dir/BankFrontend/BankFrontend.esproj"
assert_file "$dir/Bank.sln"
assert_contains "$dir/BankServer/BankServer.csproj" '<SpaRoot>..\BankFrontend</SpaRoot>'
assert_contains "$dir/BankServer/BankServer.csproj" '..\BankFrontend\BankFrontend.esproj'
assert_contains "$dir/Bank.sln" '"BankServer", "BankServer\BankServer.csproj"'
assert_contains "$dir/Bank.sln" '"BankFrontend", "BankFrontend\BankFrontend.esproj"'
assert_contains "$dir/BankFrontend/package.json" '"name": "bank-frontend"'
assert_no_file "$dir/Bank.Server"
assert_no_file "$dir/Bank.Client"
check_json_files "$dir"
check_no_template_directives "$dir"
pass "explicit server and client names"

echo "==> Custom naming preset"
dir="$WORK/custom"
new_project "$dir" -n Bank --no-scaffold-client \
  --naming custom --server-name BankServer --client-name BankFrontend

assert_file "$dir/BankServer/BankServer.csproj"
assert_file "$dir/BankFrontend/BankFrontend.esproj"
assert_file "$dir/Bank.sln"
assert_contains "$dir/BankServer/BankServer.csproj" '<SpaRoot>..\BankFrontend</SpaRoot>'
assert_contains "$dir/BankServer/BankServer.csproj" '..\BankFrontend\BankFrontend.esproj'
assert_contains "$dir/Bank.sln" '"BankServer", "BankServer\BankServer.csproj"'
assert_contains "$dir/Bank.sln" '"BankFrontend", "BankFrontend\BankFrontend.esproj"'
assert_contains "$dir/BankFrontend/package.json" '"name": "bank-frontend"'
check_json_files "$dir"
check_no_template_directives "$dir"
pass "custom naming uses both names"

echo "==> Custom naming requires both names"
dir="$WORK/custom-missing"
status=0
dotnet new aspnetcore-sv -o "$dir" --debug:custom-hive "$HIVE" -n Bank --no-scaffold-client \
  --naming custom --server-name BankServer >"$WORK/custom-missing.log" 2>&1 || status=$?
if [[ $status -eq 0 ]]; then
  cat "$WORK/custom-missing.log" >&2
  fail "custom naming accepted a missing client name"
fi
grep -qi 'client' "$WORK/custom-missing.log" \
  || { cat "$WORK/custom-missing.log" >&2; fail "missing-name error did not mention the client name"; }

dir="$WORK/custom-blank"
status=0
dotnet new aspnetcore-sv -o "$dir" --debug:custom-hive "$HIVE" -n Bank --no-scaffold-client \
  --naming custom --server-name BankServer --client-name "" >"$WORK/custom-blank.log" 2>&1 || status=$?
if [[ $status -eq 0 ]]; then
  cat "$WORK/custom-blank.log" >&2
  fail "custom naming accepted a blank client name"
fi
grep -q 'ClientNameCannotBeBlank' "$WORK/custom-blank.log" \
  || { cat "$WORK/custom-blank.log" >&2; fail "blank-name error did not mention ClientNameCannotBeBlank"; }
pass "custom naming rejects a blank client name"

echo "==> Custom names are trimmed"
dir="$WORK/custom-trimmed"
new_project "$dir" -n Bank --no-scaffold-client \
  --naming custom --server-name " BankServer " --client-name " BankFrontend "
assert_file "$dir/BankServer/BankServer.csproj"
assert_file "$dir/BankFrontend/BankFrontend.esproj"
assert_contains "$dir/BankFrontend/package.json" '"name": "bank-frontend"'
pass "surrounding whitespace is trimmed from custom names"

echo "==> Whitespace-only custom names fall back"
dir="$WORK/custom-whitespace"
new_project "$dir" -n Bank --no-scaffold-client \
  --naming custom --server-name "   " --client-name "   "
assert_file "$dir/Bank.Server/Bank.Server.csproj"
assert_file "$dir/Bank.Client/Bank.Client.esproj"
assert_contains "$dir/Bank.Server/Bank.Server.csproj" '<SpaRoot>..\Bank.Client</SpaRoot>'
assert_contains "$dir/Bank.sln" '"Bank.Server", "Bank.Server\Bank.Server.csproj"'
assert_contains "$dir/Bank.sln" '"Bank.Client", "Bank.Client\Bank.Client.esproj"'
assert_contains "$dir/Bank.Client/package.json" '"name": "bank-client"'
pass "whitespace-only custom names fall back to .Server and .Client"

echo "==> Explicit name with preset fallback"
dir="$WORK/server-only"
new_project "$dir" -n Bank --no-scaffold-client --server-name BankServer
assert_file "$dir/BankServer/BankServer.csproj"
assert_file "$dir/Bank.Client/Bank.Client.esproj"
assert_contains "$dir/Bank.Client/package.json" '"name": "bank-client"'

dir="$WORK/client-only"
new_project "$dir" -n Bank --no-scaffold-client --client-name BankFrontend
assert_file "$dir/Bank.Server/Bank.Server.csproj"
assert_file "$dir/BankFrontend/BankFrontend.esproj"
assert_contains "$dir/BankFrontend/package.json" '"name": "bank-frontend"'
check_json_files "$dir"
check_no_template_directives "$dir"
pass "single override keeps the other project from the preset"

echo "==> Defaults"
dir="$WORK/defaults"
new_project "$dir" -n Contoso --no-scaffold-client
assert_file "$dir/Contoso.Server/Program.cs"
assert_contains "$dir/Contoso.Server/Program.cs" 'app.MapGet("/weatherforecast"'
assert_contains "$dir/Contoso.Server/Program.cs" 'app.UseHttpsRedirection();'
assert_contains "$dir/Contoso.Server/Program.cs" 'app.MapFallbackToFile("200.html");'
assert_not_contains "$dir/Contoso.Server/Program.cs" 'AddControllers'
assert_file "$dir/Contoso.Client/vite.config.js"
assert_no_file "$dir/Contoso.Client/vite.config.ts"
assert_no_file "$dir/Contoso.Client/tsconfig.json"
assert_file "$dir/Contoso.Client/jsconfig.json"
assert_contains "$dir/Contoso.Client/package.json" '"name": "contoso-client"'
assert_not_contains "$dir/Contoso.Client/package.json" '"typescript"'
assert_not_contains "$dir/Contoso.Client/src/routes/+layout.svelte" 'lang="ts"'
assert_contains "$dir/Contoso.Server/Properties/launchSettings.json" '"https"'
assert_contains "$dir/Contoso.Client/vite.config.js" 'https: {'
pass "minimal API, JavaScript, HTTPS"

echo "==> Target frameworks"
for tfm in net8.0 net9.0 net10.0 net11.0; do
  case "$tfm" in
    net8.0) name="Fw80" ;;
    net9.0) name="Fw90" ;;
    net10.0) name="Fw100" ;;
    net11.0) name="Fw110" ;;
  esac

  dir="$WORK/tfm-$tfm"
  new_project "$dir" -n "$name" --no-scaffold-client --no-https -f "$tfm"

  project="$dir/$name.Server/$name.Server.csproj"
  program="$dir/$name.Server/Program.cs"

  assert_contains "$project" "<TargetFramework>$tfm</TargetFramework>"
  assert_contains "$project" '<PackageReference Include="Microsoft.AspNetCore.SpaProxy" Version="@(_AspNetCorePackageVersion)" />'
  assert_contains "$project" '_AspNetCorePackageVersion Include="@(KnownFrameworkReference'

  if [[ "$tfm" == "net8.0" ]]; then
    assert_contains "$project" '<PackageReference Include="Swashbuckle.AspNetCore" Version="10.3.1" />'
    assert_not_contains "$project" 'Microsoft.AspNetCore.OpenApi'
    assert_contains "$program" 'builder.Services.AddSwaggerGen();'
    assert_contains "$program" 'app.UseStaticFiles();'
    assert_contains "$program" 'app.UseSwagger(options => options.RouteTemplate = "openapi/{documentName}.json");'
    assert_contains "$program" 'app.UseSwaggerUI(options => options.SwaggerEndpoint("/openapi/v1.json", "v1"));'
    assert_not_contains "$program" 'AddOpenApi'
    assert_not_contains "$program" 'app.MapStaticAssets();'
  else
    assert_contains "$project" '<PackageReference Include="Microsoft.AspNetCore.OpenApi" Version="@(_AspNetCorePackageVersion)" />'
    assert_not_contains "$project" 'Swashbuckle.AspNetCore'
    assert_contains "$program" 'builder.Services.AddOpenApi();'
    assert_contains "$program" 'app.MapStaticAssets();'
    assert_contains "$program" 'app.MapOpenApi();'
    assert_not_contains "$program" 'AddSwaggerGen'
    assert_not_contains "$program" 'app.UseStaticFiles();'
  fi

  check_json_files "$dir"
  check_no_template_directives "$dir"
  pass "$tfm"
done

echo "==> Full options"
dir="$WORK/full"
new_project "$dir" -n Fabrikam --no-scaffold-client \
  --typescript -tw --controllers --no-https \
  --package-manager pnpm --spa-port 5555

assert_file "$dir/Fabrikam.sln"
assert_contains "$dir/Fabrikam.sln" 'Fabrikam.Server\Fabrikam.Server.csproj'
assert_contains "$dir/Fabrikam.sln" 'Fabrikam.Client\Fabrikam.Client.esproj'

assert_file "$dir/Fabrikam.Client/tsconfig.json"
assert_no_file "$dir/Fabrikam.Client/jsconfig.json"
assert_file "$dir/Fabrikam.Client/src/app.d.ts"
assert_file "$dir/Fabrikam.Client/src/lib/index.ts"
assert_file "$dir/Fabrikam.Client/vite.config.ts"
assert_no_file "$dir/Fabrikam.Client/vite.config.js"
assert_file "$dir/Fabrikam.Client/.vscode/settings.json"
assert_contains "$dir/Fabrikam.Client/package.json" '"name": "fabrikam-client"'
assert_contains "$dir/Fabrikam.Client/package.json" '"#lib": "./src/lib/index.js"'
assert_contains "$dir/Fabrikam.Client/package.json" '"@types/node"'
assert_contains "$dir/Fabrikam.Client/package.json" '"@tailwindcss/vite"'
assert_contains "$dir/Fabrikam.Client/package.json" '"typescript"'
assert_contains "$dir/Fabrikam.Client/src/routes/+layout.svelte" 'lang="ts"'
assert_contains "$dir/Fabrikam.Client/src/routes/+layout.svelte" 'LayoutProps'
assert_contains "$dir/Fabrikam.Client/src/routes/+page.svelte" 'interface WeatherForecast'
assert_contains "$dir/Fabrikam.Client/src/routes/layout.css" "@import 'tailwindcss';"
assert_contains "$dir/Fabrikam.Client/vite.config.ts" 'tailwindcss()'
assert_contains "$dir/Fabrikam.Client/vite.config.ts" 'port: 5555'
assert_contains "$dir/Fabrikam.Client/vite.config.ts" "fallback: '200.html'"
assert_not_contains "$dir/Fabrikam.Client/vite.config.ts" 'https: {'
assert_contains "$dir/Fabrikam.Client/Fabrikam.Client.esproj" '<SpaPackageManager>pnpm</SpaPackageManager>'
assert_contains "$dir/Fabrikam.Client/Fabrikam.Client.esproj" '<SpaInstallCommand>pnpm install</SpaInstallCommand>'
assert_contains "$dir/Fabrikam.Client/Fabrikam.Client.esproj" '<BuildCommand>pnpm run build</BuildCommand>'
assert_contains "$dir/Fabrikam.Client/Fabrikam.Client.esproj" '<StartupCommand>pnpm run dev</StartupCommand>'

assert_file "$dir/Fabrikam.Server/Controllers/WeatherForecastController.cs"
assert_contains "$dir/Fabrikam.Server/Controllers/WeatherForecastController.cs" 'namespace Fabrikam.Server.Controllers;'
assert_contains "$dir/Fabrikam.Server/Program.cs" 'builder.Services.AddControllers();'
assert_not_contains "$dir/Fabrikam.Server/Program.cs" 'AddOpenApi'
assert_not_contains "$dir/Fabrikam.Server/Program.cs" 'app.UseHttpsRedirection();'
assert_contains "$dir/Fabrikam.Server/Properties/launchSettings.json" '"http"'
assert_not_contains "$dir/Fabrikam.Server/Properties/launchSettings.json" '"https"'
assert_contains "$dir/Fabrikam.Server/Fabrikam.Server.csproj" '<SpaProxyServerUrl>http://localhost:5555</SpaProxyServerUrl>'
assert_contains "$dir/Fabrikam.Server/Fabrikam.Server.csproj" '<SpaProxyLaunchCommand>pnpm run dev</SpaProxyLaunchCommand>'

check_json_files "$dir"
check_no_template_directives "$dir"
pass "TypeScript, Tailwind, controllers, HTTP, pnpm, SPA port"

echo "==> Refresh action is opt-in"
dir="$WORK/refresh-skipped"
new_project "$dir" -n Tailspin --allow-scripts no
assert_file "$dir/.template/refresh-client.mjs"
pass "bundled scaffold kept and script available when scripts are declined"

echo "==> Refresh action is not emitted when disabled"
dir="$WORK/no-refresh"
new_project "$dir" -n Woodgrove --no-scaffold-client
assert_no_file "$dir/.template/refresh-client.mjs"
pass "no refresh script with --no-scaffold-client"

if [[ "$FULL" != true ]]; then
  echo
  echo "All structural checks passed. Run with --full for publish/runtime checks."
  exit 0
fi

command -v node >/dev/null 2>&1 || fail "--full requires node"
command -v npm >/dev/null 2>&1 || fail "--full requires npm"

echo "==> Publish and runtime smoke test"
dir="$WORK/runtime"
pub="$WORK/pub"
new_project "$dir" -n Northwind --no-scaffold-client --no-https

timeout 900 dotnet publish "$dir/Northwind.Server" -c Release -o "$pub" \
  >"$WORK/publish.log" 2>&1 \
  || { tail -40 "$WORK/publish.log" >&2; fail "dotnet publish failed"; }

assert_file "$pub/wwwroot/200.html"
assert_dir "$pub/wwwroot/_app"
assert_contains "$pub/wwwroot/200.html" 'display: contents'
pass "published static assets"

port=$(( (RANDOM % 8000) + 42000 ))
pid=""
cleanup_runtime() {
  if [[ -n "$pid" ]]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  fi
}
trap 'cleanup_runtime; cleanup' EXIT

(
  cd "$pub"
  ASPNETCORE_URLS="http://127.0.0.1:$port" ASPNETCORE_ENVIRONMENT=Production \
    exec dotnet Northwind.Server.dll
) >"$WORK/runtime.log" 2>&1 &
pid=$!

ready=false
for _ in $(seq 1 60); do
  if curl -fsS -o /dev/null "http://127.0.0.1:$port/" 2>/dev/null; then
    ready=true
    break
  fi
  sleep 1
done

if [[ "$ready" != true ]]; then
  cat "$WORK/runtime.log" >&2
  fail "server did not start on port $port"
fi

status="$(curl -s -o "$WORK/root.html" -w '%{http_code}' "http://127.0.0.1:$port/")"
[[ "$status" == 200 ]] || fail "GET / returned $status"
grep -q '<div style="display: contents">' "$WORK/root.html" || fail "GET / did not serve the SPA"

status="$(curl -s -o "$WORK/deep.html" -w '%{http_code}' "http://127.0.0.1:$port/some/deep/link")"
[[ "$status" == 200 ]] || fail "deep link returned $status"

status="$(curl -s -o "$WORK/api.json" -w '%{http_code}' "http://127.0.0.1:$port/weatherforecast")"
[[ "$status" == 200 ]] || fail "GET /weatherforecast returned $status"
grep -q 'temperatureC' "$WORK/api.json" || fail "/weatherforecast did not return forecast data"

asset="$(grep -o '/_app/immutable/[^"]*\.js' "$WORK/root.html" | head -1)"
[[ -n "$asset" ]] || fail "no _app asset referenced by the SPA"
status="$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port$asset")"
[[ "$status" == 200 ]] || fail "asset $asset returned $status"

cleanup_runtime
pid=""
pass "published app serves SPA, deep links, assets, and the weather API"

echo "==> Target framework builds"
for tfm in net8.0 net9.0 net10.0 net11.0; do
  if ! sdk_supports "$tfm"; then
    echo "  skip: no SDK for $tfm"
    continue
  fi

  case "$tfm" in
    net8.0) name="Build80" ;;
    net9.0) name="Build90" ;;
    net10.0) name="Build100" ;;
    net11.0) name="Build110" ;;
  esac

  dir="$WORK/build-$tfm"
  new_project "$dir" -n "$name" --no-scaffold-client --no-https -f "$tfm"

  timeout 900 dotnet build "$dir/$name.Server/$name.Server.csproj" -c Release \
    -p:BuildProjectReferences=false >"$WORK/build-$tfm.log" 2>&1 \
    || { tail -60 "$WORK/build-$tfm.log" >&2; fail "$tfm build failed"; }

  assets="$dir/$name.Server/obj/project.assets.json"
  assert_file "$assets"
  major_minor="${tfm#net}"
  assert_contains "$assets" "Microsoft.AspNetCore.SpaProxy/$major_minor."

  if [[ "$tfm" == "net8.0" ]]; then
    assert_contains "$assets" 'Swashbuckle.AspNetCore/10.3.1'
    assert_not_contains "$assets" 'Microsoft.AspNetCore.OpenApi/'
  else
    assert_contains "$assets" "Microsoft.AspNetCore.OpenApi/$major_minor."
    assert_not_contains "$assets" 'Swashbuckle.AspNetCore/'
  fi

  pass "$tfm build"
done

echo "==> Client refresh (JavaScript)"
dir="$WORK/refresh-js"
new_project "$dir" -n RefreshJs --allow-scripts no --no-https
(
  cd "$dir"
  node .template/refresh-client.mjs
) >"$WORK/refresh-js.log" 2>&1 \
  || { tail -80 "$WORK/refresh-js.log" >&2; fail "JavaScript client refresh failed"; }

assert_file "$dir/RefreshJs.Client/jsconfig.json"
assert_contains "$dir/RefreshJs.Client/jsconfig.json" 'vite.config.js'
assert_no_file "$dir/RefreshJs.Client/tsconfig.json"
assert_no_file "$dir/RefreshJs.Client/vite.config.ts"
assert_file "$dir/RefreshJs.Client/.npmrc"
assert_file "$dir/RefreshJs.Client/src/app.html"
assert_file "$dir/RefreshJs.Client/static/robots.txt"
assert_file "$dir/RefreshJs.Client/src/lib/index.js"
assert_contains "$dir/RefreshJs.Client/package.json" '"start": "vite dev"'
assert_contains "$dir/RefreshJs.Client/package.json" '"name": "refresh-js-client"'
assert_no_file "$dir/.template"
pass "JavaScript refresh keeps jsconfig.json, .npmrc, app.html, robots.txt, and start"

echo "==> Client refresh (TypeScript)"
dir="$WORK/refresh-ts"
new_project "$dir" -n RefreshTs --allow-scripts no --no-https --typescript -tw
(
  cd "$dir"
  node .template/refresh-client.mjs
) >"$WORK/refresh-ts.log" 2>&1 \
  || { tail -80 "$WORK/refresh-ts.log" >&2; fail "TypeScript client refresh failed"; }

assert_file "$dir/RefreshTs.Client/tsconfig.json"
assert_contains "$dir/RefreshTs.Client/tsconfig.json" 'vite.config.ts'
assert_no_file "$dir/RefreshTs.Client/jsconfig.json"
assert_no_file "$dir/RefreshTs.Client/vite.config.js"
assert_file "$dir/RefreshTs.Client/.npmrc"
assert_file "$dir/RefreshTs.Client/src/app.d.ts"
assert_file "$dir/RefreshTs.Client/src/lib/index.ts"
assert_contains "$dir/RefreshTs.Client/package.json" '"start": "vite dev"'
assert_contains "$dir/RefreshTs.Client/package.json" '"name": "refresh-ts-client"'
assert_contains "$dir/RefreshTs.Client/package.json" '"#lib": "./src/lib/index.js"'
assert_contains "$dir/RefreshTs.Client/package.json" '"@types/node"'
assert_contains "$dir/RefreshTs.Client/src/routes/+layout.svelte" 'lang="ts"'
assert_no_file "$dir/.template"
pass "TypeScript refresh keeps tsconfig.json, .npmrc, app.d.ts, and the TS layout"

echo
echo "All checks passed."
