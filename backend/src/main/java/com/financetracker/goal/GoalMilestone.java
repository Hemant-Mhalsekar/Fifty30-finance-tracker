package com.financetracker.goal;

import java.util.UUID;

/**
 * Published when money put into a goal takes it past 25%, 50%, 75% or 100% of its target (the
 * highest one crossed). Heard after the transaction commits, for the "Halfway to Laptop" push.
 */
public record GoalMilestone(UUID userId, UUID goalId, String name, int percent, long savedPaise, long targetPaise) {

    private static final int[] STEPS = {100, 75, 50, 25};

    /** The highest step this change crossed going up, or 0. Integer maths, no rounding surprises. */
    public static int crossed(long before, long after, long target) {
        if (target <= 0 || after <= before) {
            return 0;
        }
        for (int step : STEPS) {
            if (before * 100 < target * step && after * 100 >= target * step) {
                return step;
            }
        }
        return 0;
    }
}
