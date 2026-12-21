import FlutterMacOS

// Use a signed Mach-O AOT framework, even for this windowless Dart entry point.
let engine = FlutterEngine(name: "S1", project: nil, allowHeadlessExecution: true)
guard engine.run(withEntrypoint: nil) else { exit(70) }
RunLoop.main.run()
