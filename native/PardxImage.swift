import Cocoa
import Foundation
import Security
import UniformTypeIdentifiers
import WebKit

private let models: [[String: String]] = [
  ["id": "gpt-image-2", "family": "gpt", "label": "GPT Image 2"],
  ["id": "gemini-2.5-flash-image", "family": "gemini", "label": "Gemini 2.5 Flash Image"],
  ["id": "gemini-3-pro-image", "family": "gemini", "label": "Gemini 3 Pro Image"],
  ["id": "gemini-3.1-flash-image", "family": "gemini", "label": "Gemini 3.1 Flash Image"]
]

private func jsonData(_ value: Any) throws -> Data {
  try JSONSerialization.data(withJSONObject: value, options: [])
}

private func jsonText(_ value: Any) -> String {
  guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), let text = String(data: data, encoding: .utf8) else { return "null" }
  return text
}

private func jsonObject(_ data: Data) -> [String: Any]? {
  try? JSONSerialization.jsonObject(with: data) as? [String: Any]
}

private func normalizeEndpoint(_ endpoint: String) -> String {
  endpoint.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: #"/+$"#, with: "", options: .regularExpression)
}

private func nativeGeminiEndpoint(_ endpoint: String) -> Bool {
  endpoint.range(of: "generativelanguage.googleapis.com", options: .caseInsensitive) != nil || endpoint.range(of: "aiplatform.googleapis.com", options: .caseInsensitive) != nil
}

private func fileMimeType(_ path: String) -> String {
  switch URL(fileURLWithPath: path).pathExtension.lowercased() {
  case "jpg", "jpeg": return "image/jpeg"
  case "webp": return "image/webp"
  default: return "image/png"
  }
}

private func writeLaunchLog(_ message: String) {
  guard let logs = try? FileManager.default.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    .appendingPathComponent("Logs/PardxImage", isDirectory: true) else { return }
  try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
  let file = logs.appendingPathComponent("launch.log")
  let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
  guard let data = line.data(using: .utf8) else { return }
  if FileManager.default.fileExists(atPath: file.path), let handle = try? FileHandle(forWritingTo: file) {
    defer { try? handle.close() }
    _ = try? handle.seekToEnd()
    try? handle.write(contentsOf: data)
  } else {
    try? data.write(to: file, options: .atomic)
  }
}

private final class LocalStore {
  private let root: URL
  private let configURL: URL
  private let libraryURL: URL
  private let imagesURL: URL
  private let keychainService = "com.pardx.image"
  private let keychainAccount = "provider-key"

  init() throws {
    let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    root = support.appendingPathComponent("PardxImage", isDirectory: true)
    configURL = root.appendingPathComponent("connection.json")
    libraryURL = root.appendingPathComponent("library.json")
    imagesURL = root.appendingPathComponent("images", isDirectory: true)
    try FileManager.default.createDirectory(at: imagesURL, withIntermediateDirectories: true)
    if !FileManager.default.fileExists(atPath: libraryURL.path) { try writeLibrary([]) }
  }

  func connection(includeKey: Bool = false) -> [String: Any] {
    let stored = readJSON(configURL)
    var value: [String: Any] = [
      "endpoint": stored["endpoint"] as? String ?? "",
      "configured": !(stored["endpoint"] as? String ?? "").isEmpty && !readKey().isEmpty,
      "updatedAt": stored["updatedAt"] as? String ?? NSNull()
    ]
    if includeKey { value["apiKey"] = readKey() }
    return value
  }

  func saveConnection(endpoint: String, apiKey: String) throws -> [String: Any] {
    let value = normalizeEndpoint(endpoint)
    guard !value.isEmpty else { throw NSError(message: "请输入服务地址。") }
    guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw NSError(message: "请输入 API Key。") }
    try saveKey(apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
    try writeJSON(["endpoint": value, "updatedAt": ISO8601DateFormatter().string(from: Date())], to: configURL)
    return connection()
  }

  func library() -> [[String: Any]] {
    (readJSON(libraryURL)["records"] as? [[String: Any]] ?? []).map(publicRecord)
  }

  func imagePath(for id: String) -> String? {
    let records = readJSON(libraryURL)["records"] as? [[String: Any]] ?? []
    return records.first(where: { $0["id"] as? String == id })?["imagePath"] as? String
  }

  func addRecord(_ record: [String: Any]) throws -> [String: Any] {
    var records = readJSON(libraryURL)["records"] as? [[String: Any]] ?? []
    records.insert(record, at: 0)
    try writeLibrary(records)
    return publicRecord(record)
  }

  func saveImage(_ data: Data, mimeType: String, prefix: String) throws -> String {
    let extensionName = mimeType.contains("webp") ? "webp" : mimeType.contains("jpeg") ? "jpg" : "png"
    let path = imagesURL.appendingPathComponent("\(prefix)-\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(8)).\(extensionName)")
    try data.write(to: path, options: .atomic)
    return path.path
  }

  private func publicRecord(_ record: [String: Any]) -> [String: Any] {
    var value = record
    if let id = record["id"] as? String { value["imageUrl"] = "pardx://image/\(id)" }
    return value
  }

  private func readJSON(_ url: URL) -> [String: Any] {
    guard let data = try? Data(contentsOf: url), let value = jsonObject(data) else { return [:] }
    return value
  }

  private func writeLibrary(_ records: [[String: Any]]) throws { try writeJSON(["version": 1, "records": records], to: libraryURL) }
  private func writeJSON(_ value: [String: Any], to url: URL) throws { try jsonData(value).write(to: url, options: .atomic) }

  private func saveKey(_ key: String) throws {
    let attributes: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keychainService, kSecAttrAccount as String: keychainAccount]
    SecItemDelete(attributes as CFDictionary)
    var add = attributes
    add[kSecValueData as String] = Data(key.utf8)
    add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    let status = SecItemAdd(add as CFDictionary, nil)
    guard status == errSecSuccess else { throw NSError(message: "无法将 API Key 写入 macOS 钥匙串。") }
  }

  private func readKey() -> String {
    let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keychainService, kSecAttrAccount as String: keychainAccount, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
    var result: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }
    return String(data: data, encoding: .utf8) ?? ""
  }
}

private extension NSError {
  convenience init(message: String) { self.init(domain: "PardxImage", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

private final class ImageSchemeHandler: NSObject, WKURLSchemeHandler {
  let store: LocalStore
  init(store: LocalStore) { self.store = store }
  func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
    let identifier = urlSchemeTask.request.url?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
    guard let path = store.imagePath(for: identifier), let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { urlSchemeTask.didFailWithError(NSError(message: "图片不存在。")); return }
    let response = URLResponse(url: urlSchemeTask.request.url!, mimeType: fileMimeType(path), expectedContentLength: data.count, textEncodingName: nil)
    urlSchemeTask.didReceive(response); urlSchemeTask.didReceive(data); urlSchemeTask.didFinish()
  }
  func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}

private final class Bridge: NSObject, WKScriptMessageHandler {
  weak var webView: WKWebView?
  let store: LocalStore
  private var jobs: [[String: Any]] = []

  init(store: LocalStore) { self.store = store }

  func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let body = message.body as? [String: Any], let id = body["id"] as? String, let action = body["action"] as? String else { return }
    let payload = body["payload"] as? [String: Any] ?? [:]
    switch action {
    case "app:bootstrap": resolve(id, ["connection": store.connection(), "models": models, "records": store.library()])
    case "connection:save": do { resolve(id, try store.saveConnection(endpoint: payload["endpoint"] as? String ?? "", apiKey: payload["apiKey"] as? String ?? "")) } catch { reject(id, error) }
    case "connection:test": testConnection(id, payload)
    case "image:choose": chooseImage(id, payload)
    case "jobs:start": startJob(id, payload)
    case "image:export": exportImage(id, payload)
    default: reject(id, NSError(message: "未知的本地请求。"))
    }
  }

  func resolve(_ id: String, _ value: Any) { evaluate("window.__pardxResolve(\(jsonText(id)), \(jsonText(value))); ") }
  func reject(_ id: String, _ error: Error) { evaluate("window.__pardxReject(\(jsonText(id)), \(jsonText(error.localizedDescription))); ") }
  func publishJobs() { evaluate("window.__pardxJobsListener && window.__pardxJobsListener(\(jsonText(jobs))); ") }
  func evaluate(_ script: String) { DispatchQueue.main.async { self.webView?.evaluateJavaScript(script) } }

  private func startJob(_ id: String, _ payload: [String: Any]) {
    let model = payload["model"] as? String ?? ""
    let prompt = (payload["prompt"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard models.contains(where: { $0["id"] == model }), !prompt.isEmpty else { reject(id, NSError(message: "请选择模型并输入提示词。")); return }
    guard store.connection()["configured"] as? Bool == true else { reject(id, NSError(message: "请先在“模型与连接”中保存服务地址和 API Key。")); return }
    let family = models.first(where: { $0["id"] == model })?["family"] ?? "gemini"
    let job: [String: Any] = ["id": UUID().uuidString, "model": model, "family": family, "prompt": prompt, "options": payload["options"] as? [String: Any] ?? [:], "referenceData": payload["referenceData"] as? String ?? "", "maskData": payload["maskData"] as? String ?? "", "createdAt": ISO8601DateFormatter().string(from: Date()), "state": "queued"]
    jobs.append(job); resolve(id, job); publishJobs()
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      guard let self, let jobID = job["id"] as? String else { return }
      self.updateJob(jobID, state: "running")
      do { let record = try self.generate(job); self.updateJob(jobID, state: "completed", result: record) }
      catch { self.updateJob(jobID, state: "failed", error: error.localizedDescription) }
    }
  }

  private func updateJob(_ identifier: String, state: String, result: [String: Any]? = nil, error: String? = nil) {
    guard let index = jobs.firstIndex(where: { $0["id"] as? String == identifier }) else { return }
    jobs[index]["state"] = state; if let result { jobs[index]["result"] = result }; if let error { jobs[index]["error"] = error }; publishJobs()
  }

  private func testConnection(_ id: String, _ payload: [String: Any]) {
    let endpoint = normalizeEndpoint(payload["endpoint"] as? String ?? "")
    let key = payload["apiKey"] as? String ?? ""
    guard !endpoint.isEmpty, !key.isEmpty else { reject(id, NSError(message: "请输入服务地址和 API Key 后再测试。")); return }
    let base = nativeGeminiEndpoint(endpoint) && !endpoint.contains("/v1beta") ? "\(endpoint)/v1beta" : endpoint
    guard let url = URL(string: "\(base)/models") else { reject(id, NSError(message: "服务地址格式不正确。")); return }
    var request = URLRequest(url: url); request.timeoutInterval = 20
    request.setValue(nativeGeminiEndpoint(endpoint) ? key : "Bearer \(key)", forHTTPHeaderField: nativeGeminiEndpoint(endpoint) ? "x-goog-api-key" : "Authorization")
    URLSession.shared.dataTask(with: request) { _, response, error in
      if let error { self.reject(id, error); return }
      guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { self.reject(id, NSError(message: "连接失败，请检查 URL、Key 或服务商协议。")); return }
      self.resolve(id, ["ok": true, "message": "连接成功，服务端可正常响应。"])
    }.resume()
  }

  private func chooseImage(_ id: String, _ payload: [String: Any]) {
    let kind = payload["kind"] as? String ?? "reference"
    DispatchQueue.main.async {
      let panel = NSOpenPanel()
      panel.title = kind == "mask" ? "选择局部编辑遮罩" : "选择编辑图或参考图"
      panel.message = kind == "mask" ? "请选择一张 PNG 遮罩图片。" : "请选择 PNG、JPG 或 WebP 图片。"
      panel.prompt = "选择图片"
      panel.canChooseDirectories = false
      panel.canChooseFiles = true
      panel.allowsMultipleSelection = false
      panel.allowedContentTypes = (kind == "mask" ? ["png"] : ["png", "jpg", "jpeg", "webp"]).compactMap { UTType(filenameExtension: $0) }
      panel.begin { response in
        guard response == .OK, let url = panel.url else { self.resolve(id, ["canceled": true]); return }
        do {
          let data = try Data(contentsOf: url)
          guard data.count <= 15 * 1024 * 1024 else { throw NSError(message: "图片不能超过 15 MB。") }
          let mimeType = fileMimeType(url.path)
          if kind == "mask" && mimeType != "image/png" { throw NSError(message: "遮罩必须使用 PNG 图片。") }
          self.resolve(id, ["canceled": false, "name": url.lastPathComponent, "data": "data:\(mimeType);base64,\(data.base64EncodedString())"])
        } catch { self.reject(id, error) }
      }
    }
  }

  private func generate(_ job: [String: Any]) throws -> [String: Any] {
    let connection = store.connection(includeKey: true)
    let endpoint = connection["endpoint"] as? String ?? ""; let key = connection["apiKey"] as? String ?? ""
    guard !endpoint.isEmpty, !key.isEmpty else { throw NSError(message: "本地 API 连接不可用。") }
    let response: [String: Any]
    if job["family"] as? String == "gemini" && (nativeGeminiEndpoint(endpoint) || hasGeminiCatalog(endpoint, key)) { response = try requestGemini(endpoint, key, job) }
    else { response = try requestCompatible(endpoint, key, job) }
    let output = try outputImage(response)
    let imagePath = try store.saveImage(output.data, mimeType: output.mimeType, prefix: "generated")
    var record: [String: Any] = ["id": UUID().uuidString, "createdAt": ISO8601DateFormatter().string(from: Date()), "prompt": job["prompt"] as? String ?? "", "model": job["model"] as? String ?? "", "options": job["options"] as? [String: Any] ?? [:], "mode": (job["referenceData"] as? String ?? "").isEmpty ? "generate" : "edit", "imagePath": imagePath]
    if let reference = dataURL(job["referenceData"] as? String ?? "") { record["referencePath"] = try store.saveImage(reference.data, mimeType: reference.mimeType, prefix: "reference") }
    if let mask = dataURL(job["maskData"] as? String ?? "") { record["maskPath"] = try store.saveImage(mask.data, mimeType: mask.mimeType, prefix: "mask") }
    return try store.addRecord(record)
  }

  private func requestCompatible(_ endpoint: String, _ key: String, _ job: [String: Any]) throws -> [String: Any] {
    let reference = dataURL(job["referenceData"] as? String ?? "")
    let mask = dataURL(job["maskData"] as? String ?? "")
    if mask != nil && reference == nil { throw NSError(message: "局部编辑遮罩需要与编辑图一起使用。") }
    if let mask, mask.mimeType != "image/png" { throw NSError(message: "GPT 编辑遮罩必须使用 PNG 文件。") }
    let route = reference == nil ? "/images/generations" : "/images/edits"
    let normalized = normalizeEndpoint(endpoint)
    let apiRoot = normalized.hasSuffix("/v1") ? normalized : "\(normalized)/v1"
    guard let url = URL(string: apiRoot + route) else { throw NSError(message: "服务地址格式不正确。") }
    var request = URLRequest(url: url); request.httpMethod = "POST"; request.timeoutInterval = 120; request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    let parameters = try compatibleParameters(job)
    if let reference {
      let boundary = "Pardx-\(UUID().uuidString)"; request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
      var data = Data()
      let fields = ["model": job["model"] as? String ?? "", "prompt": job["prompt"] as? String ?? "", "n": "1"].merging(parameters) { _, new in new }
      for (key, value) in fields { appendField((key: key, value: value), to: &data, boundary: boundary) }
      appendBinary(reference.data, name: "image", filename: "reference", mimeType: reference.mimeType, to: &data, boundary: boundary)
      if let mask { appendBinary(mask.data, name: "mask", filename: "mask.png", mimeType: mask.mimeType, to: &data, boundary: boundary) }
      data.append("--\(boundary)--\r\n".data(using: .utf8)!); request.httpBody = data
    } else {
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      var body: [String: Any] = ["model": job["model"] as? String ?? "", "prompt": job["prompt"] as? String ?? "", "n": 1, "response_format": "b64_json"]
      parameters.forEach { body[$0.key] = $0.value }; request.httpBody = try jsonData(body)
    }
    return try perform(request)
  }

  private func compatibleParameters(_ job: [String: Any]) throws -> [String: String] {
    let options = job["options"] as? [String: Any] ?? [:]
    if job["family"] as? String == "gpt" {
      return [
        "size": try validGPTSize(options["size"] as? String ?? "1024x1024"),
        "quality": allowed(options["quality"] as? String, values: ["auto", "low", "medium", "high"], fallback: "medium"),
        "background": allowed(options["background"] as? String, values: ["auto", "opaque"], fallback: "auto"),
        "moderation": allowed(options["moderation"] as? String, values: ["auto", "low"], fallback: "auto")
      ]
    }
    let ratio = options["aspectRatio"] as? String ?? "1:1"; let size = options["imageSize"] as? String ?? "1K"
    return ["size": size, "aspect_ratio": ratio, "image_size": size]
  }

  private func requestGemini(_ endpoint: String, _ key: String, _ job: [String: Any]) throws -> [String: Any] {
    let base = endpoint.contains("/v1beta") ? endpoint : "\(endpoint)/v1beta"
    guard let url = URL(string: "\(base)/models/\(job["model"] as? String ?? ""):generateContent") else { throw NSError(message: "Gemini 服务地址格式不正确。") }
    let options = job["options"] as? [String: Any] ?? [:]
    let model = job["model"] as? String ?? ""
    let ratio = geminiAspectRatio(model: model, value: options["aspectRatio"] as? String)
    var parts: [[String: Any]] = [["text": job["prompt"] as? String ?? ""]]
    if let reference = dataURL(job["referenceData"] as? String ?? "") { parts.append(["inlineData": ["mimeType": reference.mimeType, "data": reference.data.base64EncodedString()]]) }
    var imageConfig: [String: Any] = ["aspectRatio": ratio]
    if model != "gemini-2.5-flash-image" { imageConfig["imageSize"] = geminiImageSize(model: model, value: options["imageSize"] as? String) }
    let body: [String: Any] = ["contents": [["role": "user", "parts": parts]], "generationConfig": ["responseModalities": ["IMAGE"], "imageConfig": imageConfig]]
    var request = URLRequest(url: url); request.httpMethod = "POST"; request.timeoutInterval = 120; request.setValue("application/json", forHTTPHeaderField: "Content-Type"); request.setValue(key, forHTTPHeaderField: "x-goog-api-key"); request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization"); request.httpBody = try jsonData(body)
    return try perform(request)
  }

  private func hasGeminiCatalog(_ endpoint: String, _ key: String) -> Bool {
    let normalized = normalizeEndpoint(endpoint)
    let root = normalized.contains("/v1beta") ? normalized : "\(normalized)/v1beta"
    guard let url = URL(string: "\(root)/models") else { return false }
    var request = URLRequest(url: url); request.httpMethod = "GET"; request.timeoutInterval = 20; request.setValue(key, forHTTPHeaderField: "x-goog-api-key"); request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    guard let payload = try? perform(request) else { return false }
    let entries = (payload["models"] as? [[String: Any]] ?? []) + (payload["data"] as? [[String: Any]] ?? [])
    return entries.contains { entry in
      let name = (entry["name"] as? String ?? entry["id"] as? String ?? "").replacingOccurrences(of: "models/", with: "")
      return name.contains("gemini") && name.contains("image")
    }
  }

  private func perform(_ request: URLRequest) throws -> [String: Any] {
    let semaphore = DispatchSemaphore(value: 0); var output: Result<[String: Any], Error> = .failure(NSError(message: "网络请求未完成。"))
    URLSession.shared.dataTask(with: request) { data, response, error in
      defer { semaphore.signal() }
      if let error { output = .failure(error); return }
      let payload = data.flatMap(jsonObject) ?? [:]
      guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { output = .failure(NSError(message: (payload["error"] as? [String: Any])?["message"] as? String ?? "服务端请求失败。")); return }
      output = .success(payload)
    }.resume()
    _ = semaphore.wait(timeout: .now() + 130)
    return try output.get()
  }

  private func outputImage(_ response: [String: Any]) throws -> (data: Data, mimeType: String) {
    if let encoded = (response["data"] as? [[String: Any]])?.first?["b64_json"] as? String, let data = Data(base64Encoded: encoded) { return (data, "image/png") }
    if let urlText = (response["data"] as? [[String: Any]])?.first?["url"] as? String, let url = URL(string: urlText) { return try fetchBinary(url) }
    let candidates = response["candidates"] as? [[String: Any]] ?? []
    let parts = candidates.flatMap { ($0["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? [] }
    if let inline = parts.compactMap({ $0["inlineData"] as? [String: Any] }).first, let raw = inline["data"] as? String, let data = Data(base64Encoded: raw) { return (data, inline["mimeType"] as? String ?? "image/png") }
    throw NSError(message: "服务端未返回可保存的图像数据。")
  }

  private func fetchBinary(_ url: URL) throws -> (data: Data, mimeType: String) {
    let semaphore = DispatchSemaphore(value: 0); var output: Result<(Data, String), Error> = .failure(NSError(message: "图片下载未完成。"))
    URLSession.shared.dataTask(with: url) { data, response, error in
      defer { semaphore.signal() }; if let error { output = .failure(error); return }
      guard let data, let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { output = .failure(NSError(message: "无法下载生成图片。")); return }
      output = .success((data, http.mimeType ?? "image/png"))
    }.resume(); _ = semaphore.wait(timeout: .now() + 130); return try output.get()
  }

  private func dataURL(_ value: String) -> (data: Data, mimeType: String)? {
    let chunks = value.split(separator: ",", maxSplits: 1).map(String.init)
    guard chunks.count == 2, chunks[0].hasPrefix("data:"), let data = Data(base64Encoded: chunks[1]) else { return nil }
    return (data, chunks[0].replacingOccurrences(of: "data:", with: "").replacingOccurrences(of: ";base64", with: ""))
  }

  private func allowed(_ value: String?, values: [String], fallback: String) -> String { values.contains(value ?? "") ? value! : fallback }

  private func validGPTSize(_ value: String) throws -> String {
    let pieces = value.lowercased().split(separator: "x")
    guard pieces.count == 2, let width = Int(pieces[0]), let height = Int(pieces[1]), width <= 3840, height <= 3840, width % 16 == 0, height % 16 == 0, min(width, height) > 0, max(width, height) <= min(width, height) * 3, width * height >= 655_360, width * height <= 8_294_400 else { throw NSError(message: "GPT 自定义画布不符合尺寸限制。") }
    return "\(width)x\(height)"
  }

  private func geminiAspectRatio(model: String, value: String?) -> String {
    let standard = ["1:1", "2:3", "3:2", "3:4", "4:3", "4:5", "5:4", "9:16", "16:9", "21:9"]
    let flash31 = ["1:1", "1:4", "1:8", "2:3", "3:2", "3:4", "4:1", "4:3", "4:5", "5:4", "8:1", "9:16", "16:9", "21:9"]
    return allowed(value, values: model == "gemini-3.1-flash-image" ? flash31 : standard, fallback: "1:1")
  }

  private func geminiImageSize(model: String, value: String?) -> String {
    if model == "gemini-3-pro-image" { return allowed(value, values: ["1K", "2K", "4K"], fallback: "2K") }
    return allowed(value, values: ["0.5K", "1K", "2K", "4K"], fallback: "1K")
  }

  private func appendBinary(_ content: Data, name: String, filename: String, mimeType: String, to data: inout Data, boundary: String) {
    data.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\nContent-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
    data.append(content); data.append("\r\n".data(using: .utf8)!)
  }

  private func appendField(_ field: (key: String, value: String), to data: inout Data, boundary: String) {
    data.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field.key)\"\r\n\r\n\(field.value)\r\n".data(using: .utf8)!)
  }

  private func exportImage(_ id: String, _ payload: [String: Any]) {
    guard let path = payload["imagePath"] as? String, FileManager.default.fileExists(atPath: path) else { reject(id, NSError(message: "原始图片文件不存在。")); return }
    DispatchQueue.main.async {
      let panel = NSSavePanel(); panel.nameFieldStringValue = URL(fileURLWithPath: path).lastPathComponent
      panel.begin { response in
        guard response == .OK, let target = panel.url else { self.resolve(id, ["canceled": true]); return }
        do { try FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: target); self.resolve(id, ["canceled": false]) } catch { self.reject(id, error) }
      }
    }
  }
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
  private var window: NSWindow?
  private var bridge: Bridge?

  func applicationDidFinishLaunching(_ notification: Notification) {
    writeLaunchLog("applicationDidFinishLaunching")
    let window = makeWindow()
    self.window = window
    showLoading(in: window)
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)

    DispatchQueue.main.async { [weak self] in self?.loadInterface() }
  }

  func applicationDidBecomeActive(_ notification: Notification) { restoreWindow() }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    restoreWindow()
    return true
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  private func makeWindow() -> NSWindow {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1380, height: 920), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.title = "PardxImage"
    window.minSize = NSSize(width: 1040, height: 720)
    window.center()
    window.isReleasedWhenClosed = false
    return window
  }

  private func restoreWindow() {
    guard let window else { return }
    if !window.isVisible { window.makeKeyAndOrderFront(nil) }
    NSApp.activate(ignoringOtherApps: true)
  }

  private func showLoading(in window: NSWindow) {
    let loading = NSTextField(labelWithString: "PardxImage 正在启动…")
    loading.font = .systemFont(ofSize: 17, weight: .medium)
    loading.textColor = .secondaryLabelColor
    loading.alignment = .center
    loading.frame = NSRect(x: 0, y: 0, width: 360, height: 26)
    let view = NSView(frame: window.contentView?.bounds ?? .zero)
    view.autoresizingMask = [.width, .height]
    view.addSubview(loading)
    loading.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      loading.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      loading.centerYAnchor.constraint(equalTo: view.centerYAnchor)
    ])
    window.contentView = view
  }

  private func loadInterface() {
    do {
      let store = try LocalStore(); let bridge = Bridge(store: store); let configuration = WKWebViewConfiguration(); let controller = WKUserContentController()
      controller.add(bridge, name: "pardx")
      controller.addUserScript(WKUserScript(source: bridgeScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
      configuration.userContentController = controller; configuration.setURLSchemeHandler(ImageSchemeHandler(store: store), forURLScheme: "pardx")
      let webView = WKWebView(frame: .zero, configuration: configuration); bridge.webView = webView; self.bridge = bridge
      let root = Bundle.main.resourceURL!; webView.loadFileURL(root.appendingPathComponent("index.html"), allowingReadAccessTo: root)
      guard let window else { return }
      window.contentView = webView
      writeLaunchLog("web interface loaded")
      restoreWindow()
    } catch {
      writeLaunchLog("startup error: \(error.localizedDescription)")
      showStartupError(error.localizedDescription)
    }
  }

  private func showStartupError(_ message: String) {
    guard let window else { return }
    let label = NSTextField(wrappingLabelWithString: "PardxImage 未能完成启动。\\n\\n\(message)\\n\\n请重新打开应用；若仍无法显示，请将该提示截图发给开发者。")
    label.font = .systemFont(ofSize: 15)
    label.textColor = .labelColor
    label.maximumNumberOfLines = 0
    let view = NSView(frame: window.contentView?.bounds ?? .zero)
    view.autoresizingMask = [.width, .height]
    view.addSubview(label)
    label.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 48),
      label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -48),
      label.centerYAnchor.constraint(equalTo: view.centerYAnchor)
    ])
    window.contentView = view
    restoreWindow()
  }
}

@main
private enum PardxImageApplication {
  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
  }
}

private let bridgeScript = """
window.__pardxCallbacks = new Map();
window.__pardxCall = (action, payload = {}) => new Promise((resolve, reject) => {
  const id = crypto.randomUUID(); window.__pardxCallbacks.set(id, {resolve, reject});
  window.webkit.messageHandlers.pardx.postMessage({id, action, payload});
});
window.__pardxResolve = (id, value) => { const callback = window.__pardxCallbacks.get(id); if (callback) { callback.resolve(value); window.__pardxCallbacks.delete(id); } };
window.__pardxReject = (id, message) => { const callback = window.__pardxCallbacks.get(id); if (callback) { callback.reject(new Error(message)); window.__pardxCallbacks.delete(id); } };
window.pardx = {
  getBootstrap: () => window.__pardxCall('app:bootstrap'), saveConnection: input => window.__pardxCall('connection:save', input),
  testConnection: input => window.__pardxCall('connection:test', input), startJob: input => window.__pardxCall('jobs:start', input),
  chooseImage: kind => window.__pardxCall('image:choose', {kind}),
  exportImage: record => window.__pardxCall('image:export', record), onJobsChanged: listener => { window.__pardxJobsListener = listener; return () => { window.__pardxJobsListener = null; }; }
};
"""
