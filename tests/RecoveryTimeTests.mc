import Toybox.Test;

(:test)
function recoveryDisplaysRawWholeHours(logger) {
    var values = [0, 1, 7, 96];
    for (var i = 0; i < values.size(); i++) {
        var shown = RecoveryTime.displayHours(values[i]);
        Test.assertEqual(shown[:value], values[i].format("%d"));
        Test.assertEqual(shown[:unit], "h");
        Test.assertEqual(shown[:label], values[i] == 0 ? "READY" : "RECOVERY");
    }
    return true;
}

(:test)
function recoveryZeroHoursShowsReadyCaption(logger) {
    Test.assertEqual(RecoveryTime.validHours(0), 0);
    var zero = RecoveryTime.displayHours(0);
    Test.assertEqual(zero[:value], "0");
    Test.assertEqual(zero[:unit], "h");
    Test.assertEqual(zero[:label], "READY");
    return true;
}

(:test)
function recoveryMissingOrInvalidHoursStayUnknown(logger) {
    var invalid = [null, -1, "7", 7.5, true];
    for (var i = 0; i < invalid.size(); i++) {
        Test.assertEqual(RecoveryTime.validHours(invalid[i]), null);
        var shown = RecoveryTime.displayHours(invalid[i]);
        Test.assertEqual(shown[:value], "--");
        Test.assertEqual(shown[:unit], null);
        Test.assertEqual(shown[:label], "RECOVERY");
    }
    return true;
}

(:test)
function recoveryConditionalBoxVisibility(logger) {
    Test.assertEqual(RecoveryTime.isActive(0), false);
    Test.assertEqual(RecoveryTime.isActive(null), false);
    Test.assertEqual(RecoveryTime.isActive(-1), false);
    Test.assertEqual(RecoveryTime.isActive("7"), false);
    Test.assertEqual(RecoveryTime.isActive(7.5), false);
    Test.assertEqual(RecoveryTime.isActive(1), true);
    Test.assertEqual(RecoveryTime.isActive(14), true);
    Test.assertEqual(RecoveryTime.isActive(96), true);
    return true;
}

(:test)
function solarClockUsesTwelveHourMeridiem(logger) {
    var midnight = Fmt.clock12(0);
    Test.assertEqual(midnight[0], "12:00");
    Test.assertEqual(midnight[1], "AM");

    var morning = Fmt.clock12(11 * 60 + 48);
    Test.assertEqual(morning[0], "11:48");
    Test.assertEqual(morning[1], "AM");

    var noon = Fmt.clock12(12 * 60);
    Test.assertEqual(noon[0], "12:00");
    Test.assertEqual(noon[1], "PM");

    var afternoon = Fmt.clock12(13 * 60 + 19);
    Test.assertEqual(afternoon[0], "1:19");
    Test.assertEqual(afternoon[1], "PM");
    return true;
}
