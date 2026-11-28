using Microsoft.AspNetCore.Mvc;

#if (NamingPreset == "server-client")
namespace SvelteKitApp.Server.Controllers;
#elseif (NamingPreset == "server-client-nodot")
namespace SvelteKitAppServer.Controllers;
#elseif (NamingPreset == "api-web")
namespace SvelteKitApp.Api.Controllers;
#else
namespace SvelteKitAppApi.Controllers;
#endif

[ApiController]
[Route("weatherforecast")]
public class WeatherForecastController : ControllerBase
{
    private static readonly string[] Summaries =
    [
        "Freezing", "Bracing", "Chilly", "Cool", "Mild", "Warm", "Balmy", "Hot", "Sweltering", "Scorching"
    ];

    [HttpGet]
    public IEnumerable<WeatherForecast> Get()
    {
        return Enumerable.Range(1, 5).Select(index =>
            new WeatherForecast(
                DateOnly.FromDateTime(DateTime.Now.AddDays(index)),
                Random.Shared.Next(-20, 55),
                Summaries[Random.Shared.Next(Summaries.Length)]))
            .ToArray();
    }
}

public record WeatherForecast(DateOnly Date, int TemperatureC, string? Summary)
{
    public int TemperatureF => 32 + (int)(TemperatureC / 0.5556);
}
