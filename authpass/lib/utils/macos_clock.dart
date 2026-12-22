import 'dart:ffi';

// Darwin's CLOCK_MONOTONIC_RAW (4) includes time spent asleep, like
// mach_continuous_time, and returns nanoseconds without timebase conversion.
final _nanoseconds = DynamicLibrary.process()
    .lookupFunction<Uint64 Function(Int32), int Function(int)>(
      'clock_gettime_nsec_np', // NON-NLS
    );

Duration macOSElapsed() => Duration(microseconds: _nanoseconds(4) ~/ 1000);
