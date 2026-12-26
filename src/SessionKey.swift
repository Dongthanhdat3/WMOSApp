import AppKit
import Carbon.HIToolbox

// Each registration owns a single Carbon reference. Never restore a freed
// reference, and never let a delayed retry remove a newer binding.
@MainActor final class SessionKey: NSObject, ObservableObject {
  struct Combo: Equatable {
    let code: Int, mods: Int
    init(_ code: Int, _ mods: Int) {
      self.code = code
      self.mods = mods
    }
  }
  private let signature: OSType
  private var handler: EventHandlerRef?
  private var ref: EventHotKeyRef?
  private var sequence: UInt32 = 0
  private var liveID: UInt32 = 0
  private var desired: Combo?
  private(set) var current: Combo?
  private var retry: DispatchWorkItem?
  private var ticket = 0
  private var lastPress: TimeInterval = -1
  private var held = false
  @Published private(set) var unavailable = false
  var onTrigger: (() -> Void)?
  var onAuxiliary: ((UInt16) -> Void)?
  init(_ signature: OSType) {
    self.signature = signature
    super.init()
    for name in [
      NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
      NSWorkspace.screensDidWakeNotification,
    ] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(renew), name: name, object: nil)
    }
  }
  private func install() -> Bool {
    if handler != nil { return true }
    var events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
    }
    return InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, ptr in
        var key = EventHotKeyID()
        guard let ptr, let event,
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            == noErr
        else { return OSStatus(eventNotHandledErr) }
        let owner = Unmanaged<SessionKey>.fromOpaque(ptr).takeUnretainedValue()
        return MainActor.assumeIsolated {
          let press = GetEventKind(event) == UInt32(kEventHotKeyPressed)
          if key.signature == 0x4350_4E50, let auxiliary = owner.onAuxiliary {
            if press { auxiliary(UInt16(truncatingIfNeeded: key.id)) }
            return noErr
          }
          guard key.signature == owner.signature, key.id == owner.liveID, owner.ref != nil else {
            return OSStatus(eventNotHandledErr)
          }
          if !press {
            owner.held = false
            return noErr
          }
          let now = ProcessInfo.processInfo.systemUptime
          let repeated = owner.held && now - owner.lastPress < 0.85
          owner.held = true
          owner.lastPress = now
          if !repeated {
            let id = key.id
            DispatchQueue.main.async { [weak owner] in
              guard let owner, owner.liveID == id, owner.ref != nil else { return }
              owner.onTrigger?()
            }
          }
          return noErr
        }
      }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
  }
  private func cancelRetry() {
    ticket &+= 1
    retry?.cancel()
    retry = nil
  }
  private func clear() {
    if let ref { UnregisterEventHotKey(ref) }
    ref = nil
    current = nil
    liveID = 0
    held = false
  }
  private func bind(_ combo: Combo) -> Bool {
    guard install(), let code = UInt32(exactly: combo.code), let flags = UInt32(exactly: combo.mods)
    else { return false }
    if ref != nil && current == combo { return true }
    sequence &+= 1
    var next: EventHotKeyRef?
    guard
      RegisterEventHotKey(
        code, flags, EventHotKeyID(signature: signature, id: sequence),
        GetApplicationEventTarget(), 0, &next) == noErr, let next
    else { return false }
    clear()
    ref = next
    current = combo
    liveID = sequence
    return true
  }
  // User editing the shortcut: commit only when the new shortcut is free.
  func change(to combo: Combo) -> Bool {
    if combo.code < 0 {
      reset()
      return true
    }
    guard bind(combo) else { return false }
    cancelRetry()
    desired = combo
    unavailable = false
    return true
  }
  func start(_ combo: Combo) {
    cancelRetry()
    desired = combo.code < 0 ? nil : combo
    if desired == nil {
      clear()
      unavailable = false
      return
    }
    attempt(0)
  }
  private func attempt(_ step: Int) {
    guard let desired else { return }
    if bind(desired) {
      retry = nil
      unavailable = false
      return
    }
    unavailable = true
    let stamp = ticket
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.ticket == stamp else { return }
      self.attempt(min(6, step + 1))
    }
    retry = work
    DispatchQueue.main.asyncAfter(
      deadline: .now() + [0.3, 0.8, 2, 5, 10, 20, 45][step], execute: work)
  }
  @objc func renew() {
    guard desired != nil else { return }
    cancelRetry()
    let stamp = ticket
    // Coalesce wake, unlock, and monitor notifications. Keep the working
    // binding live while the window server is changing sessions.
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.ticket == stamp else { return }
      self.clear()
      self.attempt(0)
    }
    retry = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
  }
  func reset() {
    cancelRetry()
    desired = nil
    clear()
    unavailable = false
    if let handler {
      RemoveEventHandler(handler)
      self.handler = nil
    }
  }
}
