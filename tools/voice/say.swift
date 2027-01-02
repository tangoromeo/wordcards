// Звук голоса для sounds.py. stdin: «текст» или «текст|звучание»; stdout: длина int32 и float32. С ключом spoken: «огласовки|чтение» → текст для голоса. С ключом article: «огласовки|чтение» → то же с артиклем.
import AVFoundation

if CommandLine.arguments.last == "spoken" {
    while let line = readLine() {
        let parts = line.components(separatedBy: "|")
        print(Hebrew.spoken(parts[0], reading: parts[1]).precomposedStringWithCanonicalMapping)
    }
    exit(0)
}
if CommandLine.arguments.last == "article" {
    while let line = readLine() {
        let parts = line.components(separatedBy: "|"), said = Hebrew.withArticle(parts[0], reading: parts[1])
        print("\(said.text)|\(said.reading)")
    }
    exit(0)
}
let voice = AVSpeechSynthesisVoice(language: "he-IL")!
let synthesizer = AVSpeechSynthesizer()
while let line = readLine() {
    let parts = line.components(separatedBy: "|")
    let key = NSAttributedString.Key(AVSpeechSynthesisIPANotationAttribute)
    let utterance = AVSpeechUtterance(attributedString: NSAttributedString(string: parts[0], attributes: parts.count > 1 ? [key: parts[1]] : [:]))
    utterance.voice = voice
    utterance.rate = 0.4
    var sound: [Float] = [], done = false
    synthesizer.write(utterance) { buffer in
        guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else { done = true; return }
        if let data = buffer.floatChannelData { sound += UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)) }
        else if let data = buffer.int16ChannelData { sound += UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)).map { Float($0) / 32768 } }
    }
    let start = Date()
    while !done && Date().timeIntervalSince(start) < 4 { RunLoop.main.run(mode: .default, before: Date() + 0.005) }
    var count = Int32(sound.count)
    FileHandle.standardOutput.write(Data(bytes: &count, count: 4))
    sound.withUnsafeBytes { FileHandle.standardOutput.write(Data($0)) }
}
