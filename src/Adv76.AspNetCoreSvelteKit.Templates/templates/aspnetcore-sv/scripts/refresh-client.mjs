#!/usr/bin/env node
// Refreshes the bundled SvelteKit client from the latest `sv create`.
//
// The template copies a known-good client first. This script runs afterwards,
// scaffolds a fresh client into .template/client-new, copies the template-owned
// files (Vite config, SPA layout, weather page, .esproj) over the fresh
// scaffold, validates that it builds, and only then swaps it into place.
//
// Any failure leaves the bundled client untouched. The caller uses a
// run-script post action with continueOnError, so creation still succeeds.

import fs from 'node:fs';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

const root = process.cwd();
const templateDir = path.join(root, '.template');
const newDir = path.join(templateDir, 'client-new');
const isWindows = process.platform === 'win32';
const timeoutMs = 5 * 60 * 1000;

function log(message) {
	console.error(`[aspnetcore-sv] ${message}`);
}

function fail(message) {
	throw new Error(message);
}

function readText(file) {
	return fs.readFileSync(file, 'utf8');
}

function writeText(file, text) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, text);
}

function readTag(text, tag) {
	const match = text.match(new RegExp(`<${tag}>([^<]*)</${tag}>`));
	return match ? match[1].trim() : null;
}

function findFiles(start, extension, maxDepth = 3) {
	const results = [];
	const skip = new Set([
		'node_modules',
		'bin',
		'obj',
		'.git',
		'.vs',
		'.idea',
		'.template',
		'build',
		'.svelte-kit'
	]);

	function walk(dir, depth) {
		if (depth > maxDepth) {
			return;
		}

		for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
			if (entry.name.startsWith('.')) {
				continue;
			}

			const full = path.join(dir, entry.name);

			if (entry.isDirectory()) {
				if (!skip.has(entry.name)) {
					walk(full, depth + 1);
				}
			} else if (entry.isFile() && entry.name.endsWith(extension)) {
				results.push(full);
			}
		}
	}

	walk(start, 0);
	return results;
}

function detectPackageManager(clientDir) {
	const checks = [
		['pnpm', 'pnpm-lock.yaml'],
		['yarn', 'yarn.lock'],
		['bun', 'bun.lockb'],
		['bun', 'bun.lock'],
		['npm', 'package-lock.json']
	];

	for (const [name, file] of checks) {
		if (fs.existsSync(path.join(clientDir, file))) {
			return name;
		}
	}

	return 'npm';
}

function resolveApiTarget(serverDir, useHttps) {
	const launchSettings = path.join(serverDir, 'Properties', 'launchSettings.json');

	if (fs.existsSync(launchSettings)) {
		try {
			const json = JSON.parse(readText(launchSettings));
			const profiles = json.profiles || {};
			const profile = useHttps
				? profiles.https || profiles.http
				: profiles.http || profiles.https;
			const urls = String(profile?.applicationUrl || '')
				.split(';')
				.map((value) => value.trim())
				.filter(Boolean);
			const preferred = urls.find((value) =>
				value.startsWith(useHttps ? 'https://' : 'http://')
			);

			if (preferred || urls[0]) {
				return preferred || urls[0];
			}
		} catch {
			// Fall through to the generated ports.
		}
	}

	return useHttps ? 'https://localhost:5501' : 'http://localhost:5500';
}

function run(command, args, cwd, timeout = timeoutMs) {
	const result = spawnSync(command, args, {
		cwd,
		stdio: 'inherit',
		timeout,
		shell: isWindows
	});

	if (result.error) {
		throw result.error;
	}

	if (result.status !== 0) {
		throw new Error(
			`${command} ${args.join(' ')} exited with ${result.status ?? result.signal}`
		);
	}
}

function copyTree(sourceDir, targetDir, relative = '') {
	const skipDirectories = new Set(['node_modules', '.svelte-kit', 'build', '.template']);
	const skipFiles = new Set([
		'package.json',
		'package-lock.json',
		'pnpm-lock.yaml',
		'yarn.lock',
		'bun.lockb',
		'bun.lock'
	]);

	for (const entry of fs.readdirSync(path.join(sourceDir, relative), { withFileTypes: true })) {
		const relativePath = path.join(relative, entry.name);

		if (entry.isDirectory()) {
			if (!skipDirectories.has(entry.name)) {
				fs.mkdirSync(path.join(targetDir, relativePath), { recursive: true });
				copyTree(sourceDir, targetDir, relativePath);
			}
		} else if (entry.isFile() && !skipFiles.has(entry.name)) {
			const target = path.join(targetDir, relativePath);
			fs.mkdirSync(path.dirname(target), { recursive: true });
			fs.copyFileSync(path.join(sourceDir, relativePath), target);
		}
	}
}

function mergePackageJson(templatePackage, freshPackage, typescript) {
	const merged = {
		...freshPackage,
		name: templatePackage.name || freshPackage.name
	};

	// Keep the template's scripts and add anything new from sv create.
	merged.scripts = { ...templatePackage.scripts, ...freshPackage.scripts };
	// Keep the template's dependency set, but prefer the versions sv create chose.
	merged.dependencies = { ...templatePackage.dependencies, ...freshPackage.dependencies };
	merged.devDependencies = {
		...(templatePackage.devDependencies || {}),
		...(freshPackage.devDependencies || {})
	};
	// sv create owns the #lib alias for the selected language; keep any other
	// template aliases as well.
	merged.imports = {
		...(templatePackage.imports || {}),
		...(freshPackage.imports || {})
	};

	if (typescript) {
		merged.devDependencies['@types/node'] ??= '^24.10.0';
	}

	return merged;
}

function main() {
	const esprojFiles = findFiles(root, '.esproj');

	if (esprojFiles.length !== 1) {
		fail(`Expected exactly one .esproj file, found ${esprojFiles.length}.`);
	}

	const esprojFile = esprojFiles[0];
	const clientDir = path.dirname(esprojFile);
	const clientName = path.basename(esprojFile, '.esproj');
	const clientPackagePath = path.join(clientDir, 'package.json');

	if (!fs.existsSync(clientPackagePath)) {
		fail(`Missing ${clientPackagePath}.`);
	}

	const csprojFiles = findFiles(root, '.csproj');
	const webProjects = csprojFiles.filter((file) =>
		readText(file).includes('Microsoft.NET.Sdk.Web')
	);
	const serverFile =
		webProjects.length === 1
			? webProjects[0]
			: csprojFiles.length === 1
				? csprojFiles[0]
				: null;

	if (!serverFile) {
		fail('Could not identify the ASP.NET Core server project.');
	}

	const serverDir = path.dirname(serverFile);
	const esprojText = readText(esprojFile);
	const packageJson = JSON.parse(readText(clientPackagePath));
	const packageManager =
		readTag(esprojText, 'SpaPackageManager') || detectPackageManager(clientDir);
	const typescript = fs.existsSync(path.join(clientDir, 'tsconfig.json'));
	const tailwind =
		Boolean(
			packageJson.devDependencies?.['@tailwindcss/vite'] ||
				packageJson.devDependencies?.tailwindcss
		) ||
		(() => {
			const layoutCss = path.join(clientDir, 'src', 'routes', 'layout.css');
			return (
				fs.existsSync(layoutCss) &&
				readText(layoutCss).includes("@import 'tailwindcss'")
			);
		})();

	const spaUrl = readTag(readText(serverFile), 'SpaProxyServerUrl') || 'https://localhost:5173';
	const useHttps = spaUrl.startsWith('https:');
	const spaPort = Number(new URL(spaUrl).port || 5173);
	const apiTarget = resolveApiTarget(serverDir, useHttps);

	log(
		`Refreshing ${clientName} with sv create ` +
			`(${packageManager}, ${typescript ? 'TypeScript' : 'JavaScript'}` +
			`${tailwind ? ', Tailwind CSS' : ''}, port ${spaPort}).`
	);

	fs.rmSync(newDir, { recursive: true, force: true });
	fs.mkdirSync(newDir, { recursive: true });

	const npx = isWindows ? 'npx.cmd' : 'npx';
	const addons = ['sveltekit-adapter=adapter:static'];

	if (tailwind) {
		addons.push('tailwindcss=plugins:none');
	}

	const svArgs = [
		'--yes',
		'sv@latest',
		'create',
		newDir,
		'--template',
		'minimal'
	];

	if (typescript) {
		svArgs.push('--types', 'ts');
	} else {
		svArgs.push('--no-types');
	}

	svArgs.push(
		'--add',
		...addons,
		'--no-install',
		'--package-manager',
		packageManager,
		'--no-dir-check'
	);

	run(npx, svArgs, root);

	// Copy every template-owned client file over the fresh scaffold. The
	// template owns the SPA wiring, routes, Tailwind setup, VS Code files,
	// .npmrc, .gitignore, app.html, robots.txt, jsconfig/tsconfig, and the
	// .esproj. package.json is merged separately below.
	copyTree(clientDir, newDir);

	if (typescript) {
		fs.rmSync(path.join(newDir, 'vite.config.js'), { force: true });
		fs.rmSync(path.join(newDir, 'jsconfig.json'), { force: true });
		fs.rmSync(path.join(newDir, 'src', 'lib', 'index.js'), { force: true });
		fs.rmSync(path.join(newDir, 'src', 'routes', '+layout.js'), { force: true });
	} else {
		fs.rmSync(path.join(newDir, 'vite.config.ts'), { force: true });
		fs.rmSync(path.join(newDir, 'tsconfig.json'), { force: true });
		fs.rmSync(path.join(newDir, 'src', 'app.d.ts'), { force: true });
		fs.rmSync(path.join(newDir, 'src', 'lib', 'index.ts'), { force: true });
		fs.rmSync(path.join(newDir, 'src', 'routes', '+layout.ts'), { force: true });
	}

	const refreshedPackagePath = path.join(newDir, 'package.json');
	const refreshedPackage = mergePackageJson(
		packageJson,
		JSON.parse(readText(refreshedPackagePath)),
		typescript
	);

	writeText(refreshedPackagePath, `${JSON.stringify(refreshedPackage, null, '\t')}\n`);

	if (!refreshedPackage.devDependencies?.['@sveltejs/kit']) {
		fail('The refreshed scaffold is missing @sveltejs/kit.');
	}

	if (refreshedPackage.scripts?.start !== 'vite dev') {
		fail('The refreshed client is missing the start script.');
	}

	if (!fs.existsSync(path.join(newDir, '.npmrc'))) {
		fail('The refreshed client is missing .npmrc.');
	}

	const viteFile = path.join(newDir, typescript ? 'vite.config.ts' : 'vite.config.js');

	if (!fs.existsSync(viteFile) || !readText(viteFile).includes("fallback: '200.html'")) {
		fail('The refreshed client is missing the SPA fallback configuration.');
	}

	const configFile = path.join(newDir, typescript ? 'tsconfig.json' : 'jsconfig.json');
	const viteConfigName = typescript ? 'vite.config.ts' : 'vite.config.js';

	if (!fs.existsSync(configFile) || !readText(configFile).includes(viteConfigName)) {
		fail(`The refreshed client has an invalid ${path.basename(configFile)}.`);
	}

	const layoutFile = path.join(
		newDir,
		'src',
		'routes',
		typescript ? '+layout.ts' : '+layout.js'
	);

	if (!fs.existsSync(layoutFile) || !readText(layoutFile).includes('ssr = false')) {
		fail('The refreshed client is missing ssr = false.');
	}

	const pageFile = path.join(newDir, 'src', 'routes', '+page.svelte');

	if (!fs.existsSync(pageFile) || !readText(pageFile).includes('weatherforecast')) {
		fail('The refreshed client is missing the weather page.');
	}

	log(`Installing dependencies with ${packageManager}.`);
	run(packageManager, ['install'], newDir);

	log('Validating the SvelteKit production build.');
	run(packageManager, ['run', 'build'], newDir);

	if (!fs.existsSync(path.join(newDir, 'build', '200.html'))) {
		fail('The SvelteKit build did not produce build/200.html.');
	}

	fs.rmSync(path.join(newDir, 'build'), { recursive: true, force: true });
	fs.rmSync(path.join(newDir, '.svelte-kit'), { recursive: true, force: true });

	const backupDir = `${clientDir}.old-${process.pid}`;
	fs.rmSync(backupDir, { recursive: true, force: true });
	fs.renameSync(clientDir, backupDir);

	try {
		fs.renameSync(newDir, clientDir);
	} catch (error) {
		fs.renameSync(backupDir, clientDir);
		throw error;
	}

	fs.rmSync(backupDir, { recursive: true, force: true });
	log('Client refreshed from the latest sv create.');

	try {
		fs.rmSync(templateDir, { recursive: true, force: true });
	} catch {
		// The script itself may be locked on Windows. .template is gitignored.
	}
}

try {
	main();
} catch (error) {
	try {
		fs.rmSync(newDir, { recursive: true, force: true });
	} catch {
		// Ignore cleanup failures.
	}

	console.error(`[aspnetcore-sv] Client refresh failed: ${error?.message || error}`);
	console.error('[aspnetcore-sv] Keeping the bundled SvelteKit scaffold.');
	process.exitCode = 1;
}
