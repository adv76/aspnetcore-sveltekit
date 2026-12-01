var builder = WebApplication.CreateBuilder(args);

#if (UseControllers)
builder.Services.AddControllers();
#else
builder.Services.AddOpenApi();
#endif

var app = builder.Build();

app.UseDefaultFiles();
app.MapStaticAssets();

#if (!UseControllers)
if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
}
#endif

#if (!NoHttps)
app.UseHttpsRedirection();
#endif

#if (UseControllers)
app.MapControllers();
#else
var summaries = new[]
{
    "Freezing", "Bracing", "Chilly", "Cool", "Mild", "Warm", "Balmy", "Hot", "Sweltering", "Scorching"
};

app.MapGet("/weatherforecast", () =>
{
    var forecast = Enumerable.Range(1, 5).Select(index =>
        new WeatherForecast(
            DateOnly.FromDateTime(DateTime.Now.AddDays(index)),
            Random.Shared.Next(-20, 55),
            summaries[Random.Shared.Next(summaries.Length)]))
        .ToArray();

    return forecast;
})
.WithName("GetWeatherForecast");
#endif

app.MapFallbackToFile("200.html");

app.Run();

#if (!UseControllers)
internal record WeatherForecast(DateOnly Date, int TemperatureC, string? Summary)
{
    public int TemperatureF => 32 + (int)(TemperatureC / 0.5556);
}
#endif
