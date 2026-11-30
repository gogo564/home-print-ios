import SwiftUI

/// App 与分享扩展共用的打印参数编辑器（对应 1180 网页端的参数）
struct OptionsEditor: View {
    @Binding var options: PrintOptions
    /// 为 true 时不套 Section，便于嵌入 DisclosureGroup 等容器
    var embedded: Bool = false

    var body: some View {
        if embedded {
            rows
        } else {
            Section(header: Text("打印参数")) { rows }
        }
    }

    @ViewBuilder
    private var rows: some View {
            Stepper(value: $options.copies, in: 1...99) {
                Text("份数：\(options.copies)")
            }

            Toggle("彩色打印", isOn: $options.color)

            Picker("单双面", selection: $options.duplex) {
                Text("单面").tag("one-sided")
                Text("双面（长边翻页）").tag("two-sided-long-edge")
                Text("双面（短边翻页）").tag("two-sided-short-edge")
            }

            Picker("页面", selection: $options.pageSet) {
                Text("全部页").tag("all")
                Text("奇数页").tag("odd")
                Text("偶数页").tag("even")
            }

            TextField("页码范围，如 1-3,5", text: $options.pageRange)
                .keyboardType(.numbersAndPunctuation)
                .autocapitalization(.none)
                .disableAutocorrection(true)

            Picker("纸张", selection: $options.paperSize) {
                Text("A4").tag("A4")
                Text("Letter").tag("Letter")
                Text("A5").tag("A5")
                Text("Legal").tag("Legal")
            }

            Picker("方向", selection: $options.orientation) {
                Text("纵向").tag("portrait")
                Text("横向").tag("landscape")
            }

            Picker("缩放", selection: $options.printScaling) {
                Text("自动适应").tag("auto-fit")
                Text("适应纸张").tag("fit")
                Text("填充纸张").tag("fill")
                Text("不缩放").tag("none")
            }

            Toggle("镜像打印", isOn: $options.mirror)
    }
}
