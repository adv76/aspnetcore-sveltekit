import adapter from '@sveltejs/adapter-static';
import { sveltekit } from '@sveltejs/kit/vite';
//#if (UseTailwind)
import tailwindcss from '@tailwindcss/vite';
//#endif
import { defineConfig } from 'vite';
import fs from 'node:fs';
import path from 'node:path';
import child_process from 'node:child_process';
import { env } from 'node:process';

const baseFolder = env.APPDATA
	? `${env.APPDATA}/ASP.NET/https`
	: `${env.HOME}/.aspnet/https`;

const certificateName = 'aspnetcore-sveltekit';
const certFilePath = path.join(baseFolder, `${certificateName}.pem`);
const keyFilePath = path.join(baseFolder, `${certificateName}.key`);

if (!fs.existsSync(baseFolder)) {
	fs.mkdirSync(baseFolder, { recursive: true });
}

//#if (!NoHttps)
if (!fs.existsSync(certFilePath) || !fs.existsSync(keyFilePath)) {
	const result = child_process.spawnSync(
		'dotnet',
		[
			'dev-certs',
			'https',
			'--export-path',
			certFilePath,
			'--format',
			'Pem',
			'--no-password'
		],
		{ stdio: 'inherit' }
	);

	if (result.status !== 0) {
		throw new Error('Could not create certificate.');
	}
}
//#endif

//#if (!NoHttps)
const target = env.ASPNETCORE_HTTPS_PORT
	? `https://localhost:${env.ASPNETCORE_HTTPS_PORT}`
	: env.ASPNETCORE_URLS
		? env.ASPNETCORE_URLS.split(';')[0]
		: 'https://localhost:5501';
//#else
const target = env.ASPNETCORE_URLS
	? env.ASPNETCORE_URLS.split(';')[0]
	: 'http://localhost:5500';
//#endif

export default defineConfig({
	plugins: [
//#if (UseTailwind)
		tailwindcss(),
//#endif
		sveltekit({
			compilerOptions: {
				// Force runes mode for the project, except for libraries. Can be removed in svelte 6.
				runes: ({ filename }) =>
					filename.split(/[/\\]/).includes('node_modules') ? undefined : true
			},
			adapter: adapter({ fallback: '200.html' })
		})
	],
	server: {
		port: 5173,
		strictPort: true,
//#if (!NoHttps)
		https: {
			key: fs.readFileSync(keyFilePath),
			cert: fs.readFileSync(certFilePath)
		},
//#endif
		proxy: {
			'/weatherforecast': {
				target,
				secure: false
			}
		}
	}
});
