// Recebe trabalhos do CUPS em 127.0.0.1:19600 e envia a KP-IM600 por Bluetooth LE.
import Foundation
import AppKit
import CoreBluetooth
import UserNotifications
setbuf(stdout, nil)

let port: UInt16 = 19600
let magic = Data("REM KPIM600\r\n".utf8)      // recusa conexoes que nao venham do nosso driver
let maxJob = 64 * 1024 * 1024
let printerName = "bluetooth printer"
let serviceID = CBUUID(string: "18F0"), writeID = CBUUID(string: "2AF1")

func log(_ s: String) { NSLog("%@", s) }
func notify(_ s: String) {
  log(s)
  let c = UNMutableNotificationContent(); c.title = "KP-IM600 Bluetooth"; c.body = s
  UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
}

// Tudo aqui roda na fila principal.
final class Printer: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
  var manager: CBCentralManager!
  var device: CBPeripheral?, output: CBCharacteristic?
  var data = Data(), offset = 0, chunk = 20, burst = 0
  var completion: ((Bool) -> Void)?
  var progress = Date(), started = Date(), warned = false

  func start() {
    manager = CBCentralManager(delegate: self, queue: nil)
    Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in self.watchdog() }
  }
  func send(_ d: Data, completion c: @escaping (Bool) -> Void) {
    data = d; offset = 0; burst = 0; completion = c; started = Date(); warned = false
    search()
  }
  func search() {
    progress = Date(); output = nil
    if let d = device { manager.cancelPeripheralConnection(d); device = nil }
    guard manager.state == .poweredOn else { return }
    manager.stopScan(); manager.scanForPeripherals(withServices: nil)
  }
  func finish(_ ok: Bool) {
    guard let c = completion else { return }
    completion = nil; manager.stopScan(); data = Data()
    let d = device; device = nil; output = nil
    // Folga para a impressora esvaziar o buffer antes de desconectar.
    DispatchQueue.main.asyncAfter(deadline: .now() + (ok ? 1 : 0)) {
      if let d { self.manager.cancelPeripheralConnection(d) }
      c(ok)
    }
  }
  /// So cancela antes do primeiro byte: um BITMAP pela metade travaria a impressora.
  func cancelIfIdle() { if completion != nil, offset == 0 { log("cancelado"); finish(false) } }

  func broken(_ why: String) {
    guard completion != nil else { return }
    log(why)
    if offset == 0 { search() }
    else { notify("A conexão caiu durante a impressão. Desligue e ligue a impressora e imprima de novo."); finish(false) }
  }
  func watchdog() {
    guard completion != nil else { return }
    if offset == 0, !warned, Date().timeIntervalSince(started) > 15 {
      warned = true
      notify(manager.state == .unauthorized ? "Permita o Bluetooth em Ajustes do Sistema > Privacidade e Segurança > Bluetooth."
        : manager.state == .poweredOff ? "O Bluetooth do Mac está desligado."
        : "Impressora não encontrada. Ligue-a e desconecte-a de outros aparelhos.")
    }
    // Com dados em curso a espera e maior: a impressora pode pausar por falta de papel.
    if Date().timeIntervalSince(progress) > (offset == 0 ? 12 : 120) { broken("sem resposta") }
  }

  func centralManagerDidUpdateState(_ c: CBCentralManager) {
    log("bluetooth estado \(c.state.rawValue)")
    if completion != nil { if c.state == .poweredOn { search() } else { broken("bluetooth indisponivel") } }
  }
  func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData a: [String: Any], rssi: NSNumber) {
    let n = (a[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
    guard completion != nil, device == nil, n.lowercased() == printerName else { return }
    device = p; p.delegate = self; c.stopScan(); c.connect(p)
  }
  func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) { if p === device { p.discoverServices([serviceID]) } }
  func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { if p === device { broken("falha ao conectar") } }
  func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) { if p === device { device = nil; broken("desconectou") } }
  func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
    guard p === device else { return }
    guard let s = p.services?.first(where: { $0.uuid == serviceID }) else { return broken("servico ausente") }
    p.discoverCharacteristics([writeID], for: s)
  }
  func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
    guard p === device, output == nil else { return }
    guard let w = s.characteristics?.first(where: { $0.uuid == writeID }) else { return broken("canal ausente") }
    output = w; chunk = max(20, min(p.maximumWriteValueLength(for: .withoutResponse), 180))
    next()
  }
  func next() {
    guard let p = device, let w = output else { return }
    progress = Date()
    if offset >= data.count { log(String(format: "enviados %d bytes em %.1f s", data.count, Date().timeIntervalSince(started))); return finish(true) }
    // Blocos em sequencia, com confirmacao a cada 16 (e no ultimo): rapido sem estourar o buffer.
    while burst < 16 {
      let end = min(offset + chunk, data.count), confirm = burst == 15 || end == data.count
      if !confirm, !p.canSendWriteWithoutResponse { return }
      p.writeValue(data.subdata(in: offset..<end), for: w, type: confirm ? .withResponse : .withoutResponse)
      offset = end
      burst = confirm ? 16 : burst + 1
    }
  }
  func peripheralIsReady(toSendWriteWithoutResponse p: CBPeripheral) {
    if p === device, burst < 16, offset < data.count { next() }
  }
  func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
    guard p === device else { return }
    if let error { return broken("envio: \(error)") }
    burst = 0; next()
  }
}

func serve(_ printer: Printer) {
  let s = socket(AF_INET, SOCK_STREAM, 0)
  var one: Int32 = 1
  setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &one, 4)
  var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian
  a.sin_addr.s_addr = inet_addr("127.0.0.1"); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
  let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
  guard ok == 0, listen(s, 8) == 0 else { log("porta \(port) em uso"); exit(1) }
  log("aguardando trabalhos")
  while true {
    let c = accept(s, nil, nil)
    if c < 0 { continue }
    handle(c, printer); close(c)
  }
}
func handle(_ c: Int32, _ printer: Printer) {
  setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, [Int32(1)], 4)
  var t = timeval(tv_sec: 120, tv_usec: 0)
  setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
  var job = Data(), buf = [UInt8](repeating: 0, count: 65536)
  while true {
    let n = read(c, &buf, buf.count)
    if n < 0 { log("leitura interrompida"); return }
    if n == 0 { break }
    job.append(contentsOf: buf[0..<n])
    let k = min(job.count, magic.count)
    if job.prefix(k) != magic.prefix(k) || job.count > maxJob { log("conexao recusada"); return }
  }
  guard job.count > magic.count, job.suffix(2) == Data("\r\n".utf8) else { log("trabalho vazio ou incompleto"); return }
  log("trabalho de \(job.count) bytes")
  let done = DispatchSemaphore(value: 0)
  DispatchQueue.main.async { printer.send(job.dropFirst(magic.count).withUnsafeBytes { Data($0) }) { _ in done.signal() } }
  // O byte periodico mantem o CUPS esperando e revela se o trabalho foi cancelado.
  while done.wait(timeout: .now() + 3) == .timedOut {
    if write(c, "\n", 1) < 0 { DispatchQueue.main.async { printer.cancelIfIdle() } }
  }
}

UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
let printer = Printer()
printer.start()
Thread.detachNewThread { serve(printer) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.run()
