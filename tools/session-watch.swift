import Darwin
import Foundation

// Watches the link state and the alerts while a live session runs.
//
// Two things are watched:
//
// - The link state of every phone, taken from the app's own session report.
//   A line is written when a phone comes or goes.
//
// - The debug log, which says what kind of packet came in and went out. A
//   line is written when something worth knowing about happens: a text the
//   Mac put on the wire, an alert that arrived, a ping, a delivery.
//
// The log has no date stamps of its own, so the watcher writes the time it
// saw the line. The log never holds a message body, so neither does the
// watcher's own file.
//
// Usage: swift tools/session-watch.swift          watch until stopped
//        swift tools/session-watch.swift --once   write the state once and stop

let home = FileManager.default.homeDirectoryForCurrentUser
let appSupport = home.appending(path: "Library/Application Support/CKonnekt")
let reportURL = appSupport.appending(path: "Session/session-check.json")
let logURL = appSupport.appending(path: "Logs/ckonnekt-debug.log")
let watchURL = appSupport.appending(path: "Session/watchers.log")

let once = CommandLine.arguments.contains("--once")

// The lines in the log that are worth a line of their own.
func isInteresting(_ line: String) -> Bool {
    let markers = [
        "sending kdeconnect.sms.request",
        "dropped kdeconnect.sms.request",
        "sending a text that waited for the phone",
        "the phone was away, so the text waits for it",
        "the text did not go out",
        "Android did not confirm the text in time",
        "asked the phone for a conversation with a text that is still waiting",
        "a text that waited for the phone was cancelled",
        "the phone pinged the Mac",
        "the Mac pinged",
        "to mute its ringer",
        "could not mute the phone ringer",
        "the alert from",
        "delivered notifications",
        "the notification was kept in the app",
        "the call was kept in the app",
        "could not show the call",
        "could not show the ping",
        "the ping was not shown",
        "handshake done",
        "closed a stale link",
        "the phone moved",
        "the phone shares its files",
        "asked the phone for its contacts",
    ]
    if markers.contains(where: { line.contains($0) }) { return true }
    // A packet from the phone is worth a line when it carries something a
    // person can see: an alert, a ping, a call, a file.
    guard line.contains("packet from") else { return false }
    let carries = [
        "kdeconnect.notification",
        "kdeconnect.share.request",
        "kdeconnect.ping",
        "kdeconnect.calls",
        "kdeconnect.telephony",
    ]
    return carries.contains { line.contains($0) }
}

/// The time, in the words a person can read.
func stamp() -> String {
    let formatter = DateFormatter()
    formatter.locale = .current
    formatter.dateFormat = "HH:mm:ss"
    return formatter.string(from: Date.now)
}

/// Writes a line to the watcher's own file, and to the console.
func write(_ line: String) {
    let text = line + "\n"
    if !FileManager.default.fileExists(atPath: watchURL.path) {
        FileManager.default.createFile(
            atPath: watchURL.path,
            contents: nil,
            attributes: [.posixPermissions: 0o600]
        )
    }
    if let data = text.data(using: .utf8) {
        if let handle = try? FileHandle(forWritingTo: watchURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        }
    }
    print(line)
    fflush(stdout)
}

/// The link state of every phone, from the app's own report.
func linkStates() -> [String: String] {
    guard let data = try? Data(contentsOf: reportURL),
          let report = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let devices = report["devices"] as? [[String: Any]]
    else { return [:] }
    var states: [String: String] = [:]
    for device in devices {
        let name = device["name"] as? String ?? "?"
        let status = device["status"] as? String ?? "?"
        states[name] = status
    }
    return states
}

/// How far into the log the watcher has read.
var logOffset: UInt64 = 0

/// Reads what the log says since the last time, and writes the interesting
/// lines.
func readLog() {
    guard let handle = try? FileHandle(forReadingFrom: logURL) else { return }
    defer { try? handle.close() }
    let size = handle.seekToEndOfFile()
    if size < logOffset {
        // The log was rotated. Start again from the top.
        logOffset = 0
        write("\(stamp()) log: the log was rotated")
    }
    guard size > logOffset else { return }
    try? handle.seek(toOffset: logOffset)
    let data = handle.readData(ofLength: Int(size - logOffset))
    logOffset = size
    guard let text = String(data: data, encoding: .utf8) else { return }
    for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
        let line = String(line)
        guard isInteresting(line) else { continue }
        write("\(stamp()) log: \(line)")
    }
}

/// Writes the current state, once.
func reportOnce() {
    for (name, status) in linkStates().sorted(by: { $0.key < $1.key }) {
        write("\(stamp()) link: \(name) is \(status)")
    }
    readLog()
}

// The watcher's own file is in the app's private folder.
try? FileManager.default.createDirectory(
    at: appSupport.appending(path: "Session"),
    withIntermediateDirectories: true
)
try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: watchURL.path)

write("\(stamp()) watcher: started")

if once {
    reportOnce()
    write("\(stamp()) watcher: done")
    exit(0)
}

// A live watch starts at the end of the log, so the file holds the session
// and not the months before it.
if let handle = try? FileHandle(forReadingFrom: logURL) {
    logOffset = handle.seekToEndOfFile()
    try? handle.close()
}

// Stop cleanly on Ctrl-C, so the file ends with a whole line.
//
// The signal handler runs on the main queue, and the loop below leaves the
// main queue free between rounds, so the handler gets its turn.
var running = true
var signalSources: [DispatchSourceSignal] = []
for number in [SIGINT, SIGTERM] {
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler {
        write("\(stamp()) watcher: stopped")
        running = false
    }
    source.resume()
    signalSources.append(source)
}

var lastStates: [String: String] = [:]
while running {
    let states = linkStates()
    for (name, status) in states.sorted(by: { $0.key < $1.key }) {
        if lastStates[name] != status {
            write("\(stamp()) link: \(name) is \(status)")
        }
    }
    for (name, _) in lastStates where states[name] == nil {
        write("\(stamp()) link: \(name) is gone")
    }
    lastStates = states
    readLog()
    RunLoop.current.run(until: Date.now.addingTimeInterval(1))
}
