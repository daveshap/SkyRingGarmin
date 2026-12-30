import Toybox.Lang;
import Toybox.Math;

// Solar position from Astronomical Almanac approximations; lunar position
// from Lunar (Meeus periodic ephemeris). Double day counts avoid 32-bit
// Float loss of sidereal precision. All returned angles are degrees.
module Astro {

    const RAD = 0.017453292519943295d;

    // 8 astronomical Wheel of the Year spokes at exact 45-degree solar ecliptic longitudes:
    //   0: 0 deg (OSTARA), 1: 45 deg (BELTANE), 2: 90 deg (LITHA), 3: 135 deg (LAMMAS),
    //   4: 180 deg (MABON), 5: 225 deg (SAMHAIN), 6: 270 deg (YULE), 7: 315 deg (IMBOLC)
    const SABBAT_NAMES = [
        "OSTARA", "BELTANE", "LITHA", "LAMMAS",
        "MABON", "SAMHAIN", "YULE", "IMBOLC"
    ];

    function sabbatName(idx as Number, south as Boolean) as String {
        var i = ((idx % 8) + 8) % 8;
        if (south) {
            i = (i + 4) % 8;
        }
        return SABBAT_NAMES[i];
    }

    function w360(x as Numeric) as Double {
        var v = x.toDouble();
        var n = (v / 360.0d).toLong();
        var r = v - n * 360.0d;
        if (r < 0.0d) {
            r += 360.0d;
        }
        return r;
    }

    function w180(x as Numeric) as Double {
        var r = w360(x);
        return (r > 180.0d) ? r - 360.0d : r;
    }

    function sind(x as Numeric) as Double {
        return Math.sin(x.toDouble() * RAD).toDouble();
    }

    function cosd(x as Numeric) as Double {
        return Math.cos(x.toDouble() * RAD).toDouble();
    }

    function asind(x as Numeric) as Double {
        var v = x.toDouble();
        if (v > 1.0d) { v = 1.0d; }
        if (v < -1.0d) { v = -1.0d; }
        return (Math.asin(v) / RAD).toDouble();
    }

    function atan2d(y as Numeric, x as Numeric) as Double {
        return (Math.atan2(y.toDouble(), x.toDouble()) / RAD).toDouble();
    }

    // Project the local sky onto the east/up/west plane of the dial. This
    // places the Moon above/below the horizontal diameter with its apparent
    // altitude, rather than assuming that +/-90 degrees of hour angle is
    // the local horizon. The north/south component is intentionally omitted.
    function moonRingAngle(hourAngle as Numeric, altitude as Numeric, azimuth as Numeric) as Float {
        var west = -cosd(altitude) * sind(azimuth);
        var up = sind(altitude);
        // At the north/south horizon the projection has no direction.
        // Use the rising/setting side without dividing by a near-zero norm.
        if (west * west + up * up < 0.00000000000000000001d) {
            return (hourAngle < 0) ? -90.0 : 90.0;
        }
        return atan2d(west, up).toFloat();
    }

    // Standard Bennett atmospheric refraction (degrees), matching Lunar.mc and -0.833 deg rise/set
    // so apparent INCL never reads -1 deg while the Sun's refracted disc is still above the horizon.
    function apparentAlt(geoAlt as Double) as Double {
        if (geoAlt > -1.0d && geoAlt < 89.0d) {
            var bend = geoAlt + 10.3d / (geoAlt + 5.11d);
            var refr = (1.02d / 60.0d) * cosd(bend) / sind(bend);
            if (refr > 0.0d) {
                return geoAlt + refr;
            }
        }
        return geoAlt;
    }

    // Hour angle (degrees, 0..180) at which the sun sits at altitude h0.
    // 180 = never goes below h0 that day, 0 = never reaches h0.
    function hourAngle(h0 as Numeric, lat as Numeric, dec as Numeric) as Double {
        var c = (sind(h0) - sind(lat) * sind(dec)) / (cosd(lat) * cosd(dec));
        if (c <= -1.0d) { return 180.0d; }
        if (c >= 1.0d) { return 0.0d; }
        return (Math.acos(c) / RAD).toDouble();
    }

    // Exact apparent solar clock minute (0..1439) for any UTC timestamp using
    // the cached solar offset (longitude + equation of time, in seconds).
    // Lets 1-Hz awake frames roll the solar hero clock on the true solar minute
    // boundary rather than waiting up to 59s for the next civil minute refresh.
    function solarMinuteAt(unix as Number, solarOffsetSec as Number) as Number {
        var daySec = ((unix + solarOffsetSec) % 86400 + 86400) % 86400;
        return (daySec / 60).toNumber();
    }

    // unix: UTC seconds. lat/lon: degrees (east positive). tzSec: local offset incl. DST.
    function compute(unix as Number, lat as Float, lon as Float, tzSec as Number) as Dictionary {
        var d = unix.toDouble() / 86400.0d - 10957.5d;   // days since J2000.0

        // --- Sun (USNO Astronomical Almanac approximation, ~1 arcmin) ---
        var g = w360(357.529d + 0.98560028d * d);
        var q = w360(280.459d + 0.98564736d * d);
        var sunLon = w360(q + 1.915d * sind(g) + 0.020d * sind(2.0d * g));
        var eps = 23.439d - 0.00000036d * d;
        var sunRa = w360(atan2d(cosd(eps) * sind(sunLon), cosd(sunLon)));
        var sunDec = asind(sind(eps) * sind(sunLon));
        var eqtMin = w180(q - sunRa) * 4.0d;              // equation of time, minutes

        var utcH = (unix % 86400).toDouble() / 3600.0d;
        var meanH = w360((utcH + lon / 15.0d) * 15.0d) / 15.0d;                  // mean solar time
        var trueH = w360((utcH + lon / 15.0d + eqtMin / 60.0d) * 15.0d) / 15.0d; // sundial time
        var sunH = (trueH - 12.0d) * 15.0d;               // hour angle, -180..180, 0 = solar noon
        var offsetSec = Fmt.round(lon.toDouble() * 240.0d + eqtMin * 60.0d);

        // Apparent sun elevation above the horizon now, and today's apparent maximum (at solar noon).
        var geoSunAlt = asind(sind(lat) * sind(sunDec) + cosd(lat) * cosd(sunDec) * cosd(sunH));
        var geoPeak = 90.0d - (lat.toDouble() - sunDec).abs();
        var sunAlt = apparentAlt(geoSunAlt);
        var peak = apparentAlt(geoPeak);

        var hRise = hourAngle(-0.833d, lat, sunDec);
        var hGold = hourAngle(6.0d, lat, sunDec);
        var hCivil = hourAngle(-6.0d, lat, sunDec);
        var hNaut = hourAngle(-12.0d, lat, sunDec);
        var hAstro = hourAngle(-18.0d, lat, sunDec);

        // Local clock minutes of sunrise / sunset (-1 when the sun does not rise or set).
        var noonLocalMin = (12.0d - lon / 15.0d - eqtMin / 60.0d) * 60.0d + tzSec.toDouble() / 60.0d;
        var riseSpanMin = hRise * 4.0d;
        var riseMin = -1;
        var setMin = -1;
        if (hRise > 0.0d && hRise < 180.0d) {
            var rm = Fmt.round(noonLocalMin - riseSpanMin);
            var sm = Fmt.round(noonLocalMin + riseSpanMin);
            riseMin = ((rm % 1440) + 1440) % 1440;
            setMin = ((sm % 1440) + 1440) % 1440;
        }

        // Rounded minutes until the next horizon crossing (never 0m while still before crossing).
        var up = (sunH > -hRise) && (sunH < hRise);
        var toNext;
        if (up) {
            toNext = hRise - sunH;
        } else if (sunH >= hRise) {
            toNext = 360.0d - sunH - hRise;
        } else {
            toNext = -hRise - sunH;
        }
        var nextMin = (toNext * 4.0d + 0.5d).toNumber();
        if (nextMin < 1 && toNext > 0.0d) {
            nextMin = 1;
        }

        // Next Wheel of the Year Sabbat countdown via 2-step Newton refinement on USNO
        // apparent solar ecliptic longitude (exact 45-deg orbital spokes, leap-year accurate
        // every year: 0 Ostara, 45 Beltane, 90 Litha, 135 Lammas, 180 Mabon, 225 Samhain,
        // 270 Yule, 315 Imbolc).
        var oct = (sunLon / 45.0d).toNumber() % 8;
        var sabbatIdx = (oct + 1) % 8;
        var targetLon = (oct + 1) * 45.0d;
        var dtSab = w360(targetLon - sunLon) / 0.98564736d;
        for (var ni = 0; ni < 2; ni++) {
            var dS = d + dtSab;
            var gS = w360(357.529d + 0.98560028d * dS);
            var qS = w360(280.459d + 0.98564736d * dS);
            var lonS = w360(qS + 1.915d * sind(gS) + 0.020d * sind(2.0d * gS));
            var spdS = 0.98564736d + 0.03342d * cosd(gS) + 0.000698d * cosd(2.0d * gS);
            dtSab += w180(targetLon - lonS) / spdS;
        }
        if (dtSab < 0.0d) {
            dtSab = 0.0d;
        }

        // Lunar periodic ephemeris: phase, local hour angle, apparent altitude, next syzygy.
        var lunar = Lunar.position(unix, lat, lon);

        return {
            :sunH => sunH.toFloat(),
            :alt => sunAlt.toFloat(),
            :peak => peak.toFloat(),
            :trueMin => (trueH * 60.0d).toNumber() % 1440,
            :meanMin => (meanH * 60.0d).toNumber() % 1440,
            :solarOffsetSec => offsetSec,
            :sabbatIdx => sabbatIdx,
            :sabbatDays => Fmt.round(dtSab),
            :hRise => hRise.toFloat(),
            :hGold => hGold.toFloat(),
            :hCivil => hCivil.toFloat(),
            :hNaut => hNaut.toFloat(),
            :hAstro => hAstro.toFloat(),
            :riseMin => riseMin,
            :setMin => setMin,
            :sunUp => up,
            :nextMin => nextMin,
            :moonH => lunar[:hourAngle],
            :moonRing => moonRingAngle(lunar[:hourAngle], lunar[:altitude], lunar[:azimuth]),
            :moonAlt => lunar[:altitude],
            :moonUp => lunar[:horizon] > 0,
            :moonAz => lunar[:azimuth],
            :illum => lunar[:illumination],
            :waxing => lunar[:waxing],
            :syzygyDays => Fmt.round(lunar[:syzygyDays] as Float),
            :south => lat < 0.0
        };
    }
}
