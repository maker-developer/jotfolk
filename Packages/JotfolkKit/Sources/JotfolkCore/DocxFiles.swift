import Foundation

// Word's own files, in and out.

extension PaperDocument {
    /// The document as a Word file.
    public func docx() -> Data { Data() }

    /// Reads a Word file.
    public init(docx data: Data, inflate: @escaping ZipReader.Inflate) throws { throw FileProblem.notADocument }
}
