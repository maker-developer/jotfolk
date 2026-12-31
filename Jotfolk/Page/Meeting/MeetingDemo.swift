#if DEBUG
import AVFoundation
import Foundation
import JotfolkCore
import JotfolkData
import SwiftData

/// Screenshots: `-meetingDemo new|live|away|done|said|notes` opens a made-up meeting; `notes` has them
/// written there and then, `away` leaves it recording from Projects. `bring` and `-meetingFile <path>`: a
/// real sound, written down on the device.
@MainActor
enum MeetingDemo {
    static let shows: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.firstIndex(of: "-meetingDemo").map { $0 + 1 < arguments.count ? arguments[$0 + 1] : "new" }
    }()
    static var isOn: Bool { shows != nil }

    static let lines: [Meeting.Line] = [
        .init(at: 2, to: 14, text: "Buenos días a todos. Empezamos con el presupuesto de la web, que era lo que quedó pendiente."),
        .init(at: 16, to: 38, text: "He hablado con el proveedor y son dos mil cuatrocientos euros al año, con el mantenimiento incluido. Es un poco más que lo de ahora, pero nos quitamos dos herramientas."),
        .init(at: 41, to: 52, text: "Me parece bien. Lo aprobamos entonces. Luis, ¿puedes enviar el contrato antes del viernes?"),
        .init(at: 53, to: 58, text: "Sí, lo mando el jueves."),
        .init(at: 63, to: 80, text: "Otra cosa: falta decidir si lanzamos en enero o en febrero. Marketing prefiere febrero porque tendrán el vídeo."),
        .init(at: 82, to: 95, text: "Lo dejamos abierto hasta la próxima reunión. Yo preparo una lista con lo que falta para cada fecha."),
    ]

    static let answer = #"{"title": "Presupuesto y lanzamiento de la web", "summary": "Se aprueba el presupuesto de la web: 2.400 € al año con mantenimiento. La fecha de lanzamiento queda abierta entre enero y febrero.", "topics": [{"title": "Presupuesto", "points": ["2.400 € al año, mantenimiento incluido", "Sustituye dos herramientas de ahora"]}, {"title": "Lanzamiento", "points": ["Marketing prefiere febrero: tendrán el vídeo"]}], "decisions": ["Se aprueba el presupuesto de la web"], "tasks": [{"text": "Preparar la lista de lo que falta para cada fecha", "who": null, "due": "2026-12-29"}, {"text": "Enviar el contrato", "who": "Luis", "due": "2026-12-31"}], "questions": ["¿Se lanza en enero o en febrero?"]}"#

    static func open(in context: ModelContext, _ app: AppModel) {
        guard let shows else { return }
        let repository = PageRepository(context: context), page = repository.makeMeeting()
        guard let block = page.meetingBlock else { return }
        if !["new", "bring", "mic"].contains(shows) {
            repository.setText(page.orderedBlocks[1], "Preguntar a Luis por las dos herramientas")
            repository.rename(page, to: "Reunión, 24 dic, 10:30")
        }
        if ["done", "said", "notes"].contains(shows) {
            let wave: [Int] = (0..<72).map { (step: Int) -> Int in
                let x = Double(step)
                let swing: Double = abs(sin(x * 0.9) * cos(x * 0.23))
                return 18 + Int(70 * swing)
            }
            repository.setMeeting(block, Meeting(began: .now, seconds: 97, lines: lines, wave: wave, language: "es_ES", ownTitle: page.title))
            repository.setRecording(block, data: sound, filename: "Reunión.wav")
            if shows != "notes", let minutes = MeetingMinutes.read(answer) {
                repository.write(minutes, under: block, words: .init(summary: "Resumen", jobs: "Tareas", decisions: "Decisiones", questions: "Por aclarar", notes: "Mis notas") { $0.date().formatted(.written.day().month(.abbreviated)) })
            }
        }
        if shows == "away" { app.go(to: .library) } else { app.open(page) }
        if ["live", "away"].contains(shows) { MeetingRecorder.shared.pretend(block, in: context) }
        let arguments = ProcessInfo.processInfo.arguments
        if shows == "bring", let index = arguments.firstIndex(of: "-meetingFile"), index + 1 < arguments.count {
            Task {
                await MeetingRecorder.shared.bring(URL(fileURLWithPath: arguments[index + 1]), into: block, in: context)
                print("MEETING \(block.meeting.seconds) \(block.asset?.data.count ?? 0) \(MeetingRecorder.shared.problems)\n\(block.meeting.timedText)")
            }
        }
        if shows == "mic" {
            Task {
                await MeetingRecorder.shared.start(block, in: context)
                try? await Task.sleep(for: .seconds(2))
                MeetingRecorder.shared.pause()
                try? await Task.sleep(for: .seconds(1))
                MeetingRecorder.shared.resume()
                try? await Task.sleep(for: .seconds(2))
                print("MEETING mic \(MeetingRecorder.shared.phase) \(MeetingRecorder.shared.elapsed) \(MeetingRecorder.shared.levels.count) levels")
                MeetingRecorder.shared.finish()
                while block.asset == nil, MeetingRecorder.shared.isOn { try? await Task.sleep(for: .milliseconds(200)) }
                let data = block.asset?.data
                print("MEETING kept \(block.meeting.seconds) s, \(data?.count ?? 0) bytes, plays \(data.flatMap { try? AVAudioPlayer(data: $0) }?.duration ?? 0), title \(page.title) \(MeetingRecorder.shared.problems)")
                context.delete(page)
                try? context.save()
            }
        }
        if shows == "notes" { Task { await MeetingRecorder.shared.write(block, in: context) } }
    }

    /// 97 seconds of a low hum, as a file.
    private static var sound: Data {
        let rate = 8000, count = rate * 97
        var data = Data("RIFF".utf8)
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        put(UInt32(36 + count)); data.append(Data("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate)); put(UInt16(1)); put(UInt16(8))
        data.append(Data("data".utf8)); put(UInt32(count))
        data.append(contentsOf: (0..<count).map { UInt8(clamping: 128 + Int(6 * sin(Double($0) * 0.12))) })
        return data
    }
}
#endif
