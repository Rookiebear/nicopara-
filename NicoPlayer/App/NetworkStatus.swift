import Network
import Observation

/// モバイル通信かどうか。データ節約の設定で使う。
@MainActor @Observable
final class NetworkStatus {
    private(set) var isCellular = false
    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let cellular = path.usesInterfaceType(.cellular)
            Task { @MainActor in self?.isCellular = cellular }
        }
        monitor.start(queue: .global(qos: .utility))
    }
}
