import SwiftUI

/// App 与分享扩展共用的打印参数编辑器
struct OptionsEditor: View {
    @Binding var options: PrintOptions

    var body: some View {
        Section(header: Text("打印参数")) {
            Stepper(value: $options.copies, in: 1...99) {
                Text("份数：\(options.copies)")
            }
            Picker("色彩", selection: $options.color) {
                Text("黑白").tag("gray")
                Text("彩色").tag("color")
            }
            Picker("奇偶页", selection: $options.pageMode) {
                Text("全部页").tag("all")
                Text("奇数页").tag("odd")
                Text("偶数页").tag("even")
            }
            Toggle("倒序打印", isOn: $options.reverse)
            HStack {
                TextField("起始页", text: $options.pageFrom)
                    .keyboardType(.numberPad)
                TextField("结束页", text: $options.pageTo)
                    .keyboardType(.numberPad)
            }
            Picker("纸张", selection: $options.paper) {
                Text("A4").tag("A4")
                Text("Letter").tag("Letter")
            }
            Picker("方向", selection: $options.orientation) {
                Text("纵向").tag("portrait")
                Text("横向").tag("landscape")
            }
        }
    }
}
