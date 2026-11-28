//#if (UseTypeScript)
<script lang="ts">
//#else
<script>
//#endif
	import './layout.css';
	import favicon from '#lib/assets/favicon.svg';
//#if (UseTypeScript)
	import type { LayoutProps } from './$types';

	let { children }: LayoutProps = $props();
//#else
	let { children } = $props();
//#endif
</script>

<svelte:head>
	<link rel="icon" href={favicon} />
</svelte:head>

{@render children()}
