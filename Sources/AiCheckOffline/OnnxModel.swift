import COnnxRuntime
import Foundation

/// An ONNX network loaded into memory. A thin layer over the C API of ONNX Runtime.
/// Not thread-safe by intent: `RussianCorrector` owns it and runs one text at a time.
final class OnnxModel {
    private let session: OpaquePointer

    init(_ file: URL) throws {
        var options: OpaquePointer?
        try Onnx.check(Onnx.api.CreateSessionOptions(&options))
        defer { Onnx.api.ReleaseSessionOptions(options) }
        // More threads barely help networks this small and would take the whole processor.
        try Onnx.check(Onnx.api.SetIntraOpNumThreads(options, 4))
        var session: OpaquePointer?
        try Onnx.check(Onnx.api.CreateSession(Onnx.environment.get().pointer, file.path, options, &session))
        self.session = session!
    }

    deinit { Onnx.api.ReleaseSession(session) }

    func run(_ inputs: KeyValuePairs<String, Tensor>, outputs: [String]) throws -> [Tensor] {
        let inputNames = inputs.map { strdup($0.key) }, outputNames = outputs.map { strdup($0) }
        defer { (inputNames + outputNames).forEach { free($0) } }
        var results = [OpaquePointer?](repeating: nil, count: outputs.count)
        try Onnx.check(Onnx.api.Run(
            session, nil,
            inputNames.map { UnsafePointer($0) }, inputs.map { $0.value.pointer }, inputs.count,
            outputNames.map { UnsafePointer($0) }, outputs.count, &results
        ))
        return results.map { Tensor(pointer: $0!) }
    }
}

final class Tensor {
    fileprivate let pointer: OpaquePointer

    fileprivate init(pointer: OpaquePointer) { self.pointer = pointer }

    deinit { Onnx.api.ReleaseValue(pointer) }

    /// One row of numbers.
    init(_ values: [Int]) throws {
        var allocator: UnsafeMutablePointer<OrtAllocator>?
        try Onnx.check(Onnx.api.GetAllocatorWithDefaultOptions(&allocator))
        var value: OpaquePointer?
        try Onnx.check(Onnx.api.CreateTensorAsOrtValue(
            allocator, [1, Int64(values.count)], 2, ONNX_TENSOR_ELEMENT_DATA_TYPE_INT64, &value
        ))
        pointer = value!
        let data = try mutableData().assumingMemoryBound(to: Int64.self)
        for (index, number) in values.enumerated() { data[index] = Int64(number) }
    }

    /// The numbers of a float tensor, cut into rows along its last dimension.
    func rows(of width: Int) throws -> [[Float]] {
        var info: OpaquePointer?
        try Onnx.check(Onnx.api.GetTensorTypeAndShape(pointer, &info))
        defer { Onnx.api.ReleaseTensorTypeAndShapeInfo(info) }
        var count = 0
        try Onnx.check(Onnx.api.GetTensorShapeElementCount(info, &count))
        let numbers = UnsafeBufferPointer(start: try mutableData().assumingMemoryBound(to: Float.self), count: count)
        return stride(from: 0, to: count, by: width).map { Array(numbers[$0..<min($0 + width, count)]) }
    }

    /// Where the largest number is.
    func argmax() throws -> Int {
        var info: OpaquePointer?
        try Onnx.check(Onnx.api.GetTensorTypeAndShape(pointer, &info))
        defer { Onnx.api.ReleaseTensorTypeAndShapeInfo(info) }
        var count = 0
        try Onnx.check(Onnx.api.GetTensorShapeElementCount(info, &count))
        let numbers = UnsafeBufferPointer(start: try mutableData().assumingMemoryBound(to: Float.self), count: count)
        return numbers.indices.max { numbers[$0] < numbers[$1] } ?? 0
    }

    private func mutableData() throws -> UnsafeMutableRawPointer {
        var data: UnsafeMutableRawPointer?
        try Onnx.check(Onnx.api.GetTensorMutableData(pointer, &data))
        return data!
    }
}

struct OnnxError: LocalizedError {
    let message: String
    var errorDescription: String? { "The built-in model couldn't run: \(message)" }
}

private enum Onnx {
    /// Created once per process, as the library requires.
    struct Environment: @unchecked Sendable {
        let pointer: OpaquePointer
    }

    static let api = OrtGetApiBase().pointee.GetApi(UInt32(ORT_API_VERSION))!.pointee

    static let environment = Result<Environment, any Error> {
        var pointer: OpaquePointer?
        try check(api.CreateEnv(ORT_LOGGING_LEVEL_ERROR, "AiCheck", &pointer))
        return Environment(pointer: pointer!)
    }

    static func check(_ status: OpaquePointer?) throws {
        guard let status else { return }
        defer { api.ReleaseStatus(status) }
        throw OnnxError(message: api.GetErrorMessage(status).map { String(cString: $0) } ?? "unknown error")
    }
}
