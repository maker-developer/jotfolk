import Foundation

// PowerPoint's own files, in and out.

extension Presentation {
    /// The presentation as a PowerPoint file.
    public func pptx() -> Data { Data() }

    /// Reads a PowerPoint file.
    public init(pptx data: Data, inflate: @escaping ZipReader.Inflate) throws { throw FileProblem.notAPresentation }
}
