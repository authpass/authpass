package design.codeux.authpass;

import java.io.File;
import java.nio.file.Files;
import java.util.Map;
import java.util.UUID;

public final class AutofillOutcomesTests {
    public static void main(String[] args) throws Exception {
        File file = new File(args[0], UUID.randomUUID().toString());
        try {
            AutofillOutcomes.record(file, 1, "submitted");
            assert !file.exists();
            assert AutofillOutcomes.collect(file, 1, true).isEmpty();
            AutofillOutcomes.record(file, 1, "submitted");
            AutofillOutcomes.record(file, 1, "private.example");
            AutofillOutcomes.record(file, 1, "cancelled");
            for (int i = 0; i < 260; i++) {
                AutofillOutcomes.record(file, 1, "unavailable");
            }
            assert file.length() == 8;
            assert AutofillOutcomes.collect(file, 1, true).equals(
                    Map.of("submitted", 1, "cancelled", 1, "unavailable", 255));
            assert AutofillOutcomes.collect(file, 1, true).isEmpty();
            AutofillOutcomes.record(file, 1, "failed");
            assert AutofillOutcomes.collect(file, 1, false).isEmpty();
            AutofillOutcomes.record(file, 1, "failed");
            assert !file.exists();
            assert AutofillOutcomes.collect(file, 1, true).isEmpty();
            AutofillOutcomes.record(file, 1, "submitted");
            assert AutofillOutcomes.collect(file, 2, true).isEmpty();
            AutofillOutcomes.record(file, 1, "submitted");
            assert AutofillOutcomes.collect(file, 2, true).isEmpty();
            Files.write(file.toPath(), new byte[]{1, 2});
            assert AutofillOutcomes.collect(file, 2, true).isEmpty();
        } finally {
            Files.deleteIfExists(file.toPath());
        }
    }
}
