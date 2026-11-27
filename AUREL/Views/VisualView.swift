import SwiftUI

struct VisualView: View {
    @State private var intensity = 0.65
    @State private var style = "Spectrum"
    private let styles = ["Spectrum", "Pulse", "Ambient", "Particles"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AUREL VISUAL").font(.system(size: 10, weight: .bold)).tracking(2).foregroundStyle(AurelTheme.accent)
                    Text("Почувствуй\nзвучание.").font(.system(size: 32, weight: .bold, design: .rounded))
                }
                visualCanvas
                Text("РЕЖИМ ВИЗУАЛИЗАЦИИ").font(.system(size: 10, weight: .bold)).tracking(1.7).foregroundStyle(AurelTheme.muted)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(styles, id: \.self) { item in
                        Button { style = item } label: {
                            HStack {
                                Text(item).font(.system(size: 13, weight: .semibold))
                                Spacer()
                                if style == item { Image(systemName: "checkmark").foregroundStyle(AurelTheme.accent) }
                            }
                            .padding(15)
                            .background(.white.opacity(style == item ? 0.09 : 0.04), in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(style == item ? AurelTheme.accent.opacity(0.5) : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
                VStack(alignment: .leading) {
                    HStack {
                        Text("Интенсивность")
                        Spacer()
                        Text("\(Int(intensity * 100))%").foregroundStyle(AurelTheme.accent)
                    }.font(.system(size: 12, weight: .medium))
                    Slider(value: $intensity, in: 0...1).tint(AurelTheme.accent)
                }
                Text("Пока это визуальная сцена-прототип. Реактивный анализ аудиосигнала и Metal-рендеринг подключаются отдельным модулем.")
                    .font(.system(size: 11)).foregroundStyle(AurelTheme.muted)
            }
            .padding(22)
            .padding(.top, 28)
        }
    }

    private var visualCanvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26).fill(
                LinearGradient(colors: [Color(red: 0.17, green: 0.12, blue: 0.08), .black],
                               startPoint: .topLeading, endPoint: .bottomTrailing))
            HStack(alignment: .center, spacing: 5) {
                ForEach(0..<34, id: \.self) { i in
                    Capsule()
                        .fill(LinearGradient(colors: [AurelTheme.accent, Color(red: 0.55, green: 0.31, blue: 0.16)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(height: CGFloat([18, 30, 48, 65, 38, 80, 52, 26, 44, 72][i % 10]) * intensity)
                }
            }
            .padding(.horizontal, 20)
            .shadow(color: AurelTheme.accent.opacity(0.25), radius: 16)
            VStack {
                HStack {
                    Text(style.uppercased()).font(.system(size: 9, weight: .bold)).tracking(2)
                    Spacer()
                    Circle().fill(AurelTheme.accent).frame(width: 6, height: 6)
                }
                Spacer()
                Text("SOUND IN MOTION").font(.system(size: 9, weight: .medium)).tracking(3).foregroundStyle(.white.opacity(0.6))
            }
            .padding(17)
        }
        .frame(height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 26))
    }
}
