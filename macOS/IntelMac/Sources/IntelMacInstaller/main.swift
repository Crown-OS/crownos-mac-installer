import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())

#if os(macOS)
  if arguments.first == "--engine" {
    Task.detached { exit(await EngineCommand.run(Array(arguments.dropFirst()))) }
    dispatchMain()
  }
  // Do not use `await` in this file: it would keep the main actor busy while the
  // window is open, and no task of the window could run.
  IntelMacInstallerApp.main()
#else
  FileHandle.standardError.write(Data("CrownOS Installer runs only on macOS\n".utf8))
  exit(1)
#endif
