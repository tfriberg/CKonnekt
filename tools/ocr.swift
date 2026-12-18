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

// The picture can be cropped before it is read: --rect x,y,w,h takes one
// part of it, so a line that runs into the next one can be told apart.
var arguments = Array(CommandLine.arguments.dropFirst())
var crop: CGRect?
if arguments.first == "--rect", arguments.count >= 2 {
    let parts = arguments[1].split(separator: ",").compactMap { Double($0) }
    if parts.count == 4 {
        crop = CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
    }
    arguments.removeFirst(2)
}

let paths = arguments
guard !paths.isEmpty else {
    FileHandle.standardError.write(Data("usage: swift tools/ocr.swift [--rect x,y,w,h] <image>...\n".utf8))
    exit(2)
}

for path in paths {
    guard let image = NSImage(contentsOfFile: path),
          let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        print("\(path): cannot read the image")
        continue
    }
    var picture = cg
    var originX = 0.0
    var originY = 0.0
    if let crop,
       let cut = cg.cropping(to: crop) {
        picture = cut
        originX = crop.origin.x
        originY = crop.origin.y
    }

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true

    do {
        try VNImageRequestHandler(cgImage: picture, options: [:]).perform([request])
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

    let width = Double(picture.width)
    let height = Double(picture.height)
    print("=== \(path) (\(Int(width))x\(Int(height))) ===")
    if crop != nil {
        print("cropped to \(Int(originX)),\(Int(originY)) \(Int(width))x\(Int(height))")
    }
    if observations.isEmpty {
        print("(no text found)")
    }
    for observation in observations {
        guard let candidate = observation.topCandidates(1).first else { continue }
        let box = observation.boundingBox
        // The box is in Vision's normalised, bottom-left origin space.
        let x = Int(box.minX * width) + Int(originX)
        let y = Int((1 - box.maxY) * height) + Int(originY)
        let w = Int(box.width * width)
        let h = Int(box.height * height)
        print(String(format: "%4d,%4d %4dx%-4d  %@", x, y, w, h, candidate.string))
    }
}
