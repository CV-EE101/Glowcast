# Glowcast

A calm SwiftUI app that rates every sunrise and sunset from 0 to 100, in the spirit of Alpenglow. It also gives you every light phase of the day.

## Run it

1. Unzip, then open `Glowcast.xcodeproj` in **Xcode 16 or newer**.
2. Click the **Glowcast** target, open **Signing & Capabilities**, pick your **Team** (a free Apple ID works for your own phone), and change the bundle identifier from `com.yourname.glowcast` to something unique.
3. Choose your iPhone or a simulator and press **Run** (⌘R). Requires iOS 17+.

On a real iPhone the first time: Settings → General → VPN & Device Management → trust your developer certificate. With a free Apple ID the app expires after 7 days; just hit Run again.

## Weather API: no key needed

Data comes from **[Open-Meteo](https://open-meteo.com)**. It's free for personal, non-commercial use with no sign-up or API key. It provides what the score needs:

- cloud cover split into **low (0–3 km), mid (3–8 km) and high (8 km+)** layers
- humidity, visibility, rain and rain probability
- up to 92 past days and 16 forecast days in one call (the app uses −10 to +10)
- many locations per request (the app fetches 7 points per refresh)

If you ever sell or publish the app commercially, buy an Open-Meteo API plan and paste the key into `Glowcast/Config.swift` (`openMeteoAPIKey`). The app switches to the paid servers automatically.

## The Glow Score (0–100)

The code is in `Glowcast/Engine/GlowScorer.swift`. It works out five parts, then multiplies them so that one bad ingredient sinks the score:

| Part | What it measures | Ideal |
|---|---|---|
| Cloud canvas | Mid and high cloud overhead to catch colour | 35–65% cover |
| Sun-side horizon | Low cloud 50, 120 and 200 km **toward the sun**, which blocks light from reaching the canvas | Clear |
| Low cloud & fog | Low cloud overhead hiding the show | Under 30% |
| Air clarity | Visibility and humidity | Long visibility, humidity under 60% |
| Rain | Rain at the event time | Dry |

`score = (0.15 + 0.85·canvas) × horizon × lowCloud × (0.55 + 0.45·clarity) × rain`, plus a **clearing-storm bonus** (+8) when rain in the previous 3 hours has stopped and the horizon is clear.

Bands: Poor 0–19 · Fair 20–39 · Good 40–59 · Great 60–79 · Epic 80–100. A cloudless sky scores about 32.

Tune it by editing the `interpolate(...)` curves and weights in `GlowScorer.evaluate`.

## Light phases

`Engine/SolarCalculator.swift` uses the NOAA solar algorithm. It was checked against published London, New York and Tromsø times and is accurate to about a minute.

| Phase | Sun angle |
|---|---|
| Astronomical twilight | −18° to −12° |
| Nautical twilight | −12° to −6° |
| First light / last light (civil) | −6° |
| Blue hour | −6° to −4° |
| Golden hour | −4° to +6° |
| Sunrise / sunset | −0.833° |

## Project layout

```
Glowcast/
  Config.swift              API key, day range, horizon sample distances
  Engine/                   Sun maths, weather client, scoring, moon phase
  Model/                    ForecastStore (app state) and location handling
  Views/                    SwiftUI screens and components
  Assets.xcassets           App icon and colours
```

The project uses Xcode's synchronised folders. Any `.swift` file you add inside `Glowcast/` is compiled automatically.
