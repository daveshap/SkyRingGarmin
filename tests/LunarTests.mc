import Toybox.Lang;
import Toybox.Test;

// Independent USNO Hillsborough, NC reference: 2026-09-24 20:00 EDT.
// https://aa.usno.navy.mil/data/celnav ; public city-center 36.075,-79.10.
// Keep each test to one current-position calculation, not an event search.
(:test)
function lunarPositionMatchesUSNO(logger) {
    var p = Lunar.position(1790294400, 36.075, -79.10);
    Test.assert((p[:hourAngle] + 57.380713).abs() < 0.03);
    Test.assert((p[:altitude] - 20.67).abs() < 0.06);
    Test.assert((p[:azimuth] - 115.903174).abs() < 0.03);
    Test.assert((p[:illumination] - 0.9671).abs() < 0.002);
    Test.assertEqual(p[:waxing], true);
    Test.assert(p[:horizon] > 0);
    return true;
}

(:test)
function lunarLongitudeIsEastPositive(logger) {
    // Same instant, longitude changed by +179.10 degrees; hour angle must
    // change by the same amount. Latitude does not affect geocentric H.
    var p = Lunar.position(1790294400, -36.075, 100.0);
    Test.assert((p[:hourAngle] - 121.719287).abs() < 0.03);
    Test.assert((p[:illumination] - 0.9671).abs() < 0.002);
    Test.assertEqual(p[:waxing], true);
    return true;
}

(:test)
function lunarBelowHorizonBeforeUSNORise(logger) {
    // 17:57 EDT: ten minutes before the reference 18:07 moonrise.
    // This is the original failure case: raw hour angle incorrectly puts the
    // Moon above the dial's diameter before it has actually risen.
    var p = Lunar.position(1790287020, 36.075, -79.10);
    Test.assert(p[:horizon] < 0);
    Test.assert(p[:hourAngle] > -90 && p[:hourAngle] < 0);
    return true;
}

(:test)
function lunarSeptember30MorningUsesLocalHorizon(logger) {
    // Reported bug: 2026-09-30 10:00 EDT in Hillsborough. The Moon is
    // about 16.57 degrees high, although its hour angle is nearly 90.
    var p = Lunar.position(1790776800, 36.075, -79.10);
    Test.assert((p[:altitude] - 16.57).abs() < 0.06);
    Test.assert(p[:hourAngle] > 85 && p[:hourAngle] < 90);
    var ring = Astro.moonRingAngle(p[:hourAngle], p[:altitude], p[:azimuth]);
    Test.assert(ring > 65 && ring < 75);
    return true;
}

(:test)
function lunarRingHasIndependentEastWestHorizon(logger) {
    Test.assert((Astro.moonRingAngle(-60, 0, 90) + 90).abs() < 0.001);
    Test.assert((Astro.moonRingAngle(60, 0, 270) - 90).abs() < 0.001);
    Test.assert(Astro.moonRingAngle(-60, 20, 90) > -90);
    Test.assert(Astro.moonRingAngle(60, 20, 270) < 90);
    Test.assert(Astro.moonRingAngle(-60, -20, 90) < -90);
    Test.assert(Astro.moonRingAngle(60, -20, 270) > 90);
    return true;
}

(:test)
function lunarRingTransitsAndDegenerateProjectionStayDefined(logger) {
    Test.assert(Astro.moonRingAngle(0, 45, 180).abs() < 0.001);
    Test.assert(Astro.moonRingAngle(0, 45, 0).abs() < 0.001);
    Test.assert((Astro.moonRingAngle(180, -45, 0).abs() - 180).abs() < 0.001);
    Test.assertEqual(Astro.moonRingAngle(-90, 0, 0), -90.0);
    Test.assertEqual(Astro.moonRingAngle(90, 0, 180), 90.0);
    return true;
}

(:test)
function lunarRingBelowHorizonBeforeRise(logger) {
    var p = Lunar.position(1790287020, 36.075, -79.10);
    var ring = Astro.moonRingAngle(p[:hourAngle], p[:altitude], p[:azimuth]);
    Test.assert(p[:altitude] < 0);
    Test.assert(ring < -90);
    return true;
}

(:test)
function lunarAboveHorizonAfterUSNORise(logger) {
    // 18:17 EDT: ten minutes after the reference 18:07 moonrise.
    var p = Lunar.position(1790288220, 36.075, -79.10);
    Test.assert(p[:horizon] > 0);
    Test.assert(p[:hourAngle] > -90 && p[:hourAngle] < 0);
    return true;
}

(:test)
function celestialCrownCountdownsMatchUSNO(logger) {
    // 2026-11-29 18:14 UTC: 22 days before Dec 21 Yule (270 deg), 9 days before Dec 9 New Moon.
    var a = Astro.compute(1795976040, 36.075, -79.10, -18000);
    Test.assertEqual(a[:sabbatIdx], 6); // YULE (270 deg)
    Test.assert(Astro.sabbatName(a[:sabbatIdx] as Number, false).equals("YULE"));
    Test.assert(Astro.sabbatName(a[:sabbatIdx] as Number, true).equals("LITHA"));
    Test.assertEqual(a[:sabbatDays], 22);
    Test.assertEqual(a[:waxing], false);
    Test.assertEqual(a[:syzygyDays], 9);

    // 3 minutes before sunset on Sep 24, 2026 (23:07 UTC): sunUp is true and apparent INCL
    // includes Bennett refraction so Fmt.round(alt) is 0 deg (never -1 deg while sun is up!).
    var preSet = Astro.compute(1790291220, 36.075, -79.10, -14400);
    Test.assertEqual(preSet[:sunUp], true);
    Test.assert(Fmt.round(preSet[:alt] as Float) >= 0);
    return true;
}

(:test)
function wheelOfTheYearMultiYearAccuracy(logger) {
    // 2026-12-21 17:50Z (3h before Yule) -> YULE 0d; 23:50Z (3h after Yule) -> IMBOLC 44d (Feb 4 2027)
    var preYule = Astro.compute(1797875400, 36.075, -79.10, -18000);
    var postYule = Astro.compute(1797897000, 36.075, -79.10, -18000);
    Test.assert(Astro.sabbatName(preYule[:sabbatIdx] as Number, false).equals("YULE"));
    Test.assertEqual(preYule[:sabbatDays], 0);
    Test.assert(Astro.sabbatName(postYule[:sabbatIdx] as Number, false).equals("IMBOLC"));
    Test.assertEqual(postYule[:sabbatDays], 44);

    // 2027-03-20 17:00Z (3.5h before Ostara 0 deg) -> OSTARA 0d; 23:30Z -> BELTANE 46d (May 5 2027)
    var preOst = Astro.compute(1805562000, 36.075, -79.10, -14400);
    var postOst = Astro.compute(1805585400, 36.075, -79.10, -14400);
    Test.assert(Astro.sabbatName(preOst[:sabbatIdx] as Number, false).equals("OSTARA"));
    Test.assertEqual(preOst[:sabbatDays], 0);
    Test.assert(Astro.sabbatName(postOst[:sabbatIdx] as Number, false).equals("BELTANE"));
    Test.assertEqual(postOst[:sabbatDays], 46);

    // Leap year 2028-05-04 20:00Z (3.3h before Beltane 45 deg) -> BELTANE 0d; 2028-05-05 03:00Z -> LITHA 47d
    var preBel28 = Astro.compute(1841083200, 36.075, -79.10, -14400);
    var postBel28 = Astro.compute(1841108400, 36.075, -79.10, -14400);
    Test.assert(Astro.sabbatName(preBel28[:sabbatIdx] as Number, false).equals("BELTANE"));
    Test.assertEqual(preBel28[:sabbatDays], 0);
    Test.assert(Astro.sabbatName(postBel28[:sabbatIdx] as Number, false).equals("LITHA"));
    Test.assertEqual(postBel28[:sabbatDays], 47);

    // 2028-11-06 18:00Z (3.6h before Samhain 225 deg) -> SAMHAIN 0d; Southern Hemisphere = BELTANE 0d!
    var preSam28 = Astro.compute(1857146400, -33.8688, 151.2093, 39600);
    Test.assert(Astro.sabbatName(preSam28[:sabbatIdx] as Number, false).equals("SAMHAIN"));
    Test.assert(Astro.sabbatName(preSam28[:sabbatIdx] as Number, preSam28[:south] as Boolean).equals("BELTANE"));
    Test.assertEqual(preSam28[:sabbatDays], 0);
    return true;
}
