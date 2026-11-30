import SwiftUI

struct QueueView: View {
    @AppStorage("server") private var server = ""
    @AppStorage("token") private var token = ""
    @AppStorage("printer") private var printer = "M1213nf"

    @State private var jobs: [JobItem] = []
    @State private var stateText = ""
    @State private var message = ""
    @State private var loading = false

    var body: some View {
        NavigationView {
            List {
                if !stateText.isEmpty {
                    Section {
                        Text(stateText)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("排队中")) {
                    if loading && jobs.isEmpty {
                        Text("读取中…").foregroundColor(.secondary)
                    } else if jobs.isEmpty {
                        Text("队列为空").foregroundColor(.secondary)
                    } else {
                        ForEach(jobs) { job in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(job.id).font(.body)
                                    if let size = job.size {
                                        Text(sizeText(size))
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                                Spacer()
                                Button("取消") { cancel(job.id) }
                                    .buttonStyle(.borderless)
                                    .foregroundColor(.red)
                            }
                        }
                    }
                }

                if !message.isEmpty {
                    Section {
                        Text(message).font(.footnote).foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("打印队列")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("刷新") { load() }
                }
            }
            .onAppear { load() }
        }
    }

    private func sizeText(_ size: Int) -> String {
        if size >= 1048576 { return String(format: "%.1f MB", Double(size) / 1048576.0) }
        if size >= 1024 { return "\(size / 1024) KB" }
        return "\(size) B"
    }

    private func load() {
        let cfg = ServerConfig(baseURL: server, token: token, printer: printer)
        guard cfg.isValid else {
            message = "请先在设置里填写服务器地址"
            return
        }
        loading = true
        message = ""
        Task { @MainActor in
            do {
                let r = try await APIClient.jobs(cfg: cfg)
                jobs = r.jobs ?? []
                var parts: [String] = []
                if let states = r.printer_state {
                    for (_, v) in states { parts.append(v) }
                }
                stateText = parts.joined(separator: "\n")
            } catch {
                message = error.localizedDescription
            }
            loading = false
        }
    }

    private func cancel(_ job: String) {
        let cfg = ServerConfig(baseURL: server, token: token, printer: printer)
        Task { @MainActor in
            do {
                _ = try await APIClient.cancel(cfg: cfg, job: job)
                load()
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
