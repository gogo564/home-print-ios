import SwiftUI

struct QueueJobsView: View {
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @Environment(\.dismiss) private var dismiss
    @State private var jobs: [CUPSJob] = []
    @State private var message = ""
    @State private var loading = false
    @State private var cancelTarget: CUPSJob?

    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    private var cfg: ServerConfig {
        ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    if loading && jobs.isEmpty {
                        HStack { ProgressView(); Text("读取队列…").foregroundColor(.secondary) }
                    } else if jobs.isEmpty {
                        Text("队列是空的").foregroundColor(.secondary)
                    } else {
                        ForEach(jobs) { job in
                            row(job)
                        }
                    }
                } header: {
                    Text("待打印任务")
                }

                if !message.isEmpty {
                    Section {
                        Text(message)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    Text("队列直接读取打印机服务，只在家里 WiFi 下可用；外网访问时无法查看和取消。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("打印队列")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        load()
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    .disabled(loading)
                }
            }
            .refreshable { load() }
            .onAppear { load() }
            .onReceive(timer) { _ in
                load(silent: true)
            }
            .confirmationDialog(
                cancelTarget.map { "取消任务 \($0.name)？" } ?? "",
                isPresented: Binding(
                    get: { cancelTarget != nil },
                    set: { if !$0 { cancelTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("确认取消", role: .destructive) {
                    if let job = cancelTarget { performCancel(job) }
                    cancelTarget = nil
                }
                Button("保持打印", role: .cancel) { cancelTarget = nil }
            } message: {
                Text("这个任务正在打印，取消后可能还会再出几页。")
            }
        }
    }

    @ViewBuilder
    private func row(_ job: CUPSJob) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(job.name).lineLimit(1)
                HStack(spacing: 6) {
                    Text(job.stateText)
                        .foregroundColor(job.isActive ? .blue : .secondary)
                    Text("已打 \(job.pages) 页")
                    if !job.user.isEmpty { Text(job.user) }
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                if job.isActive {
                    cancelTarget = job
                } else {
                    performCancel(job)
                }
            } label: {
                Text("取消")
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 56, minHeight: 36)
            }
            .buttonStyle(.bordered)
            .tint(.red)
        }
        .contentShape(Rectangle())
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                if job.isActive { cancelTarget = job } else { performCancel(job) }
            } label: {
                Label("取消", systemImage: "xmark.circle")
            }
        }
    }

    private func load(silent: Bool = false) {
        guard cfg.isValid, !password.isEmpty else {
            message = "请先在设置里填写服务器和账号"
            return
        }
        if !silent { loading = true }
        let conf = cfg
        Task { @MainActor in
            do {
                let list = try await IPPClient.jobs(conf)
                jobs = list
                if !silent { message = "" }
            } catch {
                if !silent { message = error.localizedDescription }
            }
            loading = false
        }
    }

    private func performCancel(_ job: CUPSJob) {
        let conf = cfg
        message = ""
        Task { @MainActor in
            do {
                try await IPPClient.cancel(conf, jobId: job.id)
                message = "已取消：\(job.name)"
                load(silent: true)
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
