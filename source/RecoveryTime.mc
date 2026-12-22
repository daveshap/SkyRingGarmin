import Toybox.Lang;

// Display Garmin ActivityMonitor's raw whole hours. No complication minutes,
// private countdown, wake-time suppression, or source arbitration.
module RecoveryTime {
    function validHours(value) as Number? {
        return (value instanceof Number && value >= 0) ? (value as Number) : null;
    }

    // Only positive whole hours trigger the conditional recovery notification box.
    function isActive(value) as Boolean {
        var hours = validHours(value);
        return hours != null && (hours as Number) > 0;
    }
}
