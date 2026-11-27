import AppKit
import Vision

// Reads the text out of a picture and prints it as lines.
//
// Called by tools/ocr.sh: swift tools/ocr.swift <image>...
//
// Why this exists: the provider accepts at most 8 images in one prompt, and
// reading a screenshot into the model is what has stopped work over and over.
// This turns a picture into text, so a snapshot can be judged without the
// pixels ever leaving the machine.
//
// Each line is printed as its text, with the box it was found in, so the
// layout can be reasoned about too: where the text sits, and how far from
// the edge.

let paths = Array(CommandLine.arguments.dropFirst())
guard !paths.isEmpty else {
    FileHandle.standardError.write(Data("usage: swift tools/ocr.swift <image>...\n".utf8))
    exit(2)
}

for path in paths {
    guard let image = NSImage(contentsOfFile: path),
          let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        print("\(path): cannot read the image")
        continue
    }

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true

    do {
        try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
    } catch {
        print("\(path): recognition failed: \(error.localizedDescription)")
        continue
    }

    let observations = (request.results ?? []).sorted {
        // Top to bottom, then left to right, the way the eye reads.
        let dy = abs($0.boundingBox.midY - $1.boundingBox.midY)
        if dy > 0.01 { return $0.boundingBox.midY > $1.boundingBox.midY }
        return $0.boundingBox.minX < $1.boundingBox.minX
    }

    let width = Double(cg.width)
    let height = Double(cg.height)
    print("=== \(path) (\(Int(width))x\(Int(height))) ===")
    if observations.isEmpty {
        print("(no text found)")
    }
    for observation in observations {
        guard let candidate = observation.topCandidates(1).first else { continue }
        let box = observation.boundingBox
        // The box is in Vision's normalised, bottom-left origin space.
        let x = Int(box.minX * width)
        let y = Int((1 - box.maxY) * height)
        let w = Int(box.width * width)
        let h = Int(box.height * height)
        print(String(format: "%4d,%4d %4dx%-4d  %@", x, y, w, h, candidate.string))
    }
}
