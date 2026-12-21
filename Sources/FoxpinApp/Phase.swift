import Foundation
import FoxpinCore

enum Phase: Equatable {
    case idle, preparing, recording, finalizing, copied, recoverableFailure
    var live: Bool { self == .recording }
    var busy: Bool { self == .preparing || self == .recording || self == .finalizing }
}
enum TakeMode { case voice, target, silent }
