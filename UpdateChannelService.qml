import QtQuick
import Quickshell.Io
import "UpdateChannelModel.js" as Model

// One instance per shell session. As a service this clone also switches off the
// built-in update service (Omarchy 4.6.2+), which owns the same IPC target.
QtObject {
  id: root

  property bool updateAvailable: false
  property string currentChannel: "unknown"
  property string devBranch: ""
  property string lastCheckMessage: "Not checked yet"
  readonly property bool checking: _availabilityProcess.running

  // Set when clear() lands during a check, whose result is then out of date.
  property bool _discardCheck: false

  signal availabilityFinished(bool available)
  signal cleared

  function _start(process) {
    if (process.running) return false
    process.running = true
    return true
  }

  function refreshChannel() {
    root._start(_channelProcess)
    root._start(_devBranchProcess)
  }

  function refreshAvailability() {
    return root._start(_availabilityProcess)
  }

  function refreshAll() {
    root.refreshChannel()
    return root.refreshAvailability()
  }

  function clearAvailability() {
    root._discardCheck = _availabilityProcess.running
    root.updateAvailable = false
    root.lastCheckMessage = "Omarchy is up to date"
    root.cleared()
  }

  Component.onCompleted: root.refreshChannel()

  property IpcHandler _ipc: IpcHandler {
    target: "omarchy.system-update"

    function refresh(): void { root.refreshAvailability() }
    function clear(): void { root.clearAvailability() }
  }

  property Process _channelProcess: Process {
    command: ["omarchy", "channel", "current"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.currentChannel = Model.normalizeChannel(text)
    }
  }

  property Process _devBranchProcess: Process {
    command: [
      "bash",
      "-lc",
      "if [[ ${OMARCHY_PATH:-/usr/share/omarchy} != /usr/share/omarchy ]]; "
        + "then git -C \"$OMARCHY_PATH\" branch --show-current 2>/dev/null; fi"
    ]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.devBranch = String(text || "").trim()
    }
  }

  property Process _availabilityProcess: Process {
    command: ["omarchy", "update", "available"]
    stdout: StdioCollector { id: availabilityOutput; waitForEnd: true }
    onExited: function(exitCode) {
      var discard = root._discardCheck
      root._discardCheck = false
      if (discard) return

      var message = String(availabilityOutput.text || "").trim()
      if (message !== "") root.lastCheckMessage = message
      // Any other code is a failed check, which says nothing about updates.
      if (exitCode === 0 || exitCode === 1)
        root.updateAvailable = exitCode === 0
      root.availabilityFinished(root.updateAvailable)
    }
  }

  property Timer _availabilityTimer: Timer {
    interval: 21600000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refreshAvailability()
  }
}
