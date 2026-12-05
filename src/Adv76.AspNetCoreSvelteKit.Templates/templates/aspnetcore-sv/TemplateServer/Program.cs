var builder = WebApplication.CreateBuilder(args);

#if (UseControllers)
builder.Services.AddControllers();
#else
#if (Framework == "net8.0")
builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen();
#else
builder.Services.AddOpenApi();
#endif
#endif

var app = builder.Build();

app.UseDefaultFiles();
#if (Framework == "net8.0")
app.UseStaticFiles();
#else
app.MapStaticAssets();
#endif

#if (!UseControllers)
#if (Framework == "net8.0")
if (app.Environment.IsDevelopment())
{
    app.UseSwagger(options => options.RouteTemplate = "openapi/{documentName}.json");
    app.UseSwaggerUI(options => options.SwaggerEndpoint("/openapi/v1.json", "v1"));
}
#else
if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
}
#endif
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
