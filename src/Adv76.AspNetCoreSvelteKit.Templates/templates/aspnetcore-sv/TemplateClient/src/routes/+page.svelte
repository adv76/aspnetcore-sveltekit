//#if (UseTypeScript)
<script lang="ts">
//#else
<script>
//#endif
	import { onMount } from 'svelte';
//#if (UseTypeScript)
	interface WeatherForecast {
		date: string;
		temperatureC: number;
		temperatureF: number;
		summary: string;
	}

	let forecasts = $state<WeatherForecast[]>([]);
//#else
	let forecasts = $state([]);
//#endif
	let loading = $state(true);
	let error = $state('');

	onMount(async () => {
		try {
			const response = await fetch('/weatherforecast');
			if (!response.ok) {
				throw new Error(`Request failed with status ${response.status}`);
			}

			forecasts = await response.json();
		} catch (err) {
			error = err instanceof Error ? err.message : String(err);
		} finally {
			loading = false;
		}
	});
</script>

<svelte:head>
	<title>Weather forecast</title>
</svelte:head>

<main>
	<h1>Weather forecast</h1>
	<p>This page fetches data from the ASP.NET Core API.</p>

	{#if loading}
		<p>Loading…</p>
	{:else if error}
		<p class="error">{error}</p>
	{:else}
		<table>
			<thead>
				<tr>
					<th>Date</th>
					<th>Temp. (C)</th>
					<th>Temp. (F)</th>
					<th>Summary</th>
				</tr>
			</thead>
			<tbody>
				{#each forecasts as forecast}
					<tr>
						<td>{forecast.date}</td>
						<td>{forecast.temperatureC}</td>
						<td>{forecast.temperatureF}</td>
						<td>{forecast.summary}</td>
					</tr>
				{/each}
			</tbody>
		</table>
	{/if}
</main>
