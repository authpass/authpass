package design.codeux.authpass;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.HashMap;
import java.util.Map;

/** Private, disposable counters shared by the picker and launcher engines.
 * The picker can exit before an HTTP request completes. Keep only the build
 * number and one unsigned byte per outcome, never the order of attempts.
 */
final class AutofillOutcomes {
    private static final String[] NAMES = {"submitted", "cancelled", "unavailable", "failed"};

    private static byte[] read(File file, int build) throws IOException {
        if (file.length() != Integer.BYTES + NAMES.length) {
            return null;
        }
        try (DataInputStream in = new DataInputStream(new FileInputStream(file))) {
            if (in.readInt() != build) {
                return null;
            }
            byte[] counts = new byte[NAMES.length];
            in.readFully(counts);
            return counts;
        }
    }

    private static void write(File file, int build, byte[] counts) throws IOException {
        try (DataOutputStream out = new DataOutputStream(new FileOutputStream(file))) {
            out.writeInt(build);
            out.write(counts);
        }
    }

    static synchronized void record(File file, int build, String name) throws IOException {
        for (int i = 0; i < NAMES.length; i++) {
            if (NAMES[i].equals(name)) {
                byte[] counts = read(file, build);
                // Only collect() can activate reporting for this build.
                if (counts != null && (counts[i] & 255) < 255) {
                    counts[i]++;
                    write(file, build, counts);
                }
                return;
            }
        }
    }

    static synchronized Map<String, Integer> collect(File file, int build, boolean enabled)
            throws IOException {
        Map<String, Integer> result = new HashMap<>();
        if (!enabled) {
            if (file.exists() && !file.delete()) {
                throw new IOException();
            }
            return result;
        }
        byte[] counts = read(file, build);
        if (counts != null) {
            for (int i = 0; i < NAMES.length; i++) {
                int count = counts[i] & 255;
                if (count > 0) {
                    result.put(NAMES[i], count);
                }
            }
        }
        if (counts == null || !result.isEmpty()) {
            write(file, build, new byte[NAMES.length]);
        }
        return result;
    }
}
