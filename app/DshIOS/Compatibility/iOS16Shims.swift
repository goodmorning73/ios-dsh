// iOS16Shims.swift
//
// iPadOS 16.4 兼容层（fish-pocket 移植版专用）。
//
// 上游 fish-pocket 的 deployment target 是 iOS 17.0，代码大量直接使用 iOS 17 的
// SwiftUI API（Observation 框架、新版 onChange 双参数闭包、ContentUnavailableView 等），
// 且没有任何 @available 守卫。本文件把其中「可安全同签 replacements」的 API 以同名
// 实现补齐：部署目标降到 16.4 后，SwiftUI 自带的 iOS 17 声明因可用性门控不参与重载
// 解析，调用点自动落到这里，无需逐文件改写。
//
// 语义差异说明：
//   - onChange(双参数)：旧式 onChange 只在值变化后触发；这里用隐藏的触发器视图缓存
//     旧值来还原 (old, new) 语义。initial: true 在 onAppear 补发一次。
//   - onGeometryChange：用 background(GeometryReader) 实现，尺寸变化在下一帧送达，
//     首帧可能有一次 layout 抖动。
//   - defaultScrollAnchor / scrollBounceBehavior / contentMargins：iOS 16 无对应能力，
//     降级为原样返回。聊天滚动位置依赖 app 内既有的 ScrollViewReader 逻辑兜底。
//   - ContentUnavailableView：按 iOS 17 视觉重画（SF Symbol + 标题 + 描述），布局略有差异。
import AVFoundation
import SwiftUI

// MARK: - onChange(of:initial:_:)（iOS 17 双参数闭包）

extension View {
    /// iOS 17 版 `onChange(of:initial:_:)` 的 iOS 16 替身。
    /// 双参数闭包 `{ old, new in }` 在 iOS 16 SDK 里不存在，调用点会解析到这里。
    func onChange<Value: Equatable>(
        of value: Value,
        initial: Bool = false,
        _ action: @escaping (Value, Value) -> Void
    ) -> some View {
        background(FPOnChangeTrigger(value: value, initial: initial, action: action))
    }
}

private struct FPOnChangeTrigger<Value: Equatable>: View {
    let value: Value
    let initial: Bool
    let action: (Value, Value) -> Void
    @State private var previous: Value?
    @State private var started = false

    var body: some View {
        Color.clear
            .onChange(of: value) { newValue in
                // 首包未就绪时（value 在 onAppear 前就变了）以当前值兜底。
                let old = previous ?? newValue
                previous = newValue
                action(old, newValue)
            }
            .onAppear {
                guard !started else { return }
                started = true
                if previous == nil {
                    previous = value
                    if initial { action(value, value) }
                }
            }
    }
}

// MARK: - onGeometryChange(for:of:action:)（iOS 18 回移植到 16）

extension View {
    func onGeometryChange<Value: Equatable>(
        for type: Value.Type,
        of transform: @escaping (GeometryProxy) -> Value,
        action: @escaping (Value) -> Void
    ) -> some View {
        background(FPGeometryWatcher(transform: transform, action: action))
    }
}

private struct FPGeometryWatcher<Value: Equatable>: View {
    let transform: (GeometryProxy) -> Value
    let action: (Value) -> Void
    @State private var last: Value?

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .onChange(of: transform(proxy)) { newValue in
                    if last != newValue {
                        last = newValue
                        action(newValue)
                    }
                }
                .onAppear {
                    let now = transform(proxy)
                    last = now
                    action(now)
                }
        }
    }
}

// MARK: - ContentUnavailableView（iOS 17 视图，16 重画）

/// 只覆盖本项目用到的两种构造：(title, systemImage) 与 (title, systemImage, description)。
struct ContentUnavailableView: View {
    let title: String
    let systemImage: String
    var description: Text? = nil

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    init(_ title: String, systemImage: String, description: Text) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
    }

    /// iOS 17 的 `ContentUnavailableView.search(text:)` 替身。
    static func search(text: String = "") -> ContentUnavailableView {
        ContentUnavailableView(
            text.isEmpty ? "未找到结果" : "未找到“\(text)”",
            systemImage: "magnifyingglass",
            description: Text("换个词试试。"))
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
            if let description {
                description
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(30)
    }
}

// MARK: - 装饰性/滚动行为类 API：iOS 16 无对应，降级为直通

extension View {
    func scrollBounceBehavior(_ behavior: FPBounceBehavior, options: FPBounceOptions? = nil) -> some View { self }
    func defaultScrollAnchor(_ anchor: UnitPoint?) -> some View { self }
    func defaultScrollAnchor(_ anchor: UnitPoint?, for configuration: FPScrollAnchor) -> some View { self }
    func symbolEffect(_ effect: FPSymbolEffect, options: FPSymbolEffectOptions? = nil) -> some View { self }
    func symbolEffect(_ effect: FPSymbolEffect, value: some Equatable) -> some View { self }
    func symbolEffect(_ effect: FPSymbolEffect, isActive: Bool) -> some View { self }

    /// `.contentTransition(...)` 调用点较多，逐个删改不如提供同名直通；
    /// 参数用不透明泛型承接，`.numericText()` 等静态成员由下面的占位类型提供。
    func contentTransition(_ transition: FPAnyTransition, axis: ContentTransitionAxis? = nil) -> some View { self }

    /// `.toolbar(removing:)` 在 16.4 可用，无需处理；此处只占位说明。
}

// 占位类型族：让 `.replace`、`.bounce`、`.numericText()`、`.opacity`、`.basedOnSize`
// 这些 iOS 17 静态成员在 16 目标下仍能编译（行为为空）。
// 注意：SwiftUI 自己的同名类型都带 iOS 17+ 门控，16 目标下不会参与重载。

public struct FPBounceBehavior: Equatable {
    public static let basedOnSize = FPBounceBehavior()
    public static let always = FPBounceBehavior()
}
public struct FPBounceOptions: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
}
public struct FPScrollAnchor {
    public static let alignment = FPScrollAnchor()
    public static let sizeChanges = FPScrollAnchor()
    public static let initialOffset = FPScrollAnchor()
}
public struct FPSymbolEffect {
    public static let replace = FPSymbolEffect()
    public static let bounce = FPSymbolEffect()
    public static let pulse = FPSymbolEffect()
    public static let wiggle = FPSymbolEffect()
    public static let spin = FPSymbolEffect()
    public static let squish = FPSymbolEffect()
    public static let flash = FPSymbolEffect()
    public static let rotate = FPSymbolEffect()
    public static var variableColor: FPSymbolEffect { FPSymbolEffect() }
    public var iterative: FPSymbolEffect { self }
    public var dimInactiveLayers: FPSymbolEffect { self }
    public var byLayer: FPSymbolEffect { self }
    public var scale: FPSymbolEffect { self }
    public static func variableColor(repeatCount: Int) -> FPSymbolEffect { FPSymbolEffect() }
    public static func bounce(repeatCount: Int) -> FPSymbolEffect { FPSymbolEffect() }
}
public struct FPSymbolEffectOptions: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
}
public enum ContentTransitionAxis { case horizontal, vertical }
public struct FPAnyTransition {
    public static let opacity = FPAnyTransition()
    public static func numericText(_ format: FloatingPointFormatStyle<Double>?) -> FPAnyTransition { FPAnyTransition() }
    public static func numericText(count: FPMatchesTextDigitCount) -> FPAnyTransition { FPAnyTransition() }
    public static func numericText() -> FPAnyTransition { FPAnyTransition() }
    public static func symbolEffect(_ e: FPSymbolEffect) -> FPAnyTransition { FPAnyTransition() }
}
public struct FPMatchesTextDigitCount: RawRepresentable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
}

// MARK: - UnitPoint 便捷：`.defaultScrollAnchor(.bottom)` 等直接吃系统 UnitPoint，无需占位。

// MARK: - phaseAnimator（iOS 17）：16 上应用第一个 phase 后直通，不做循环动画。
extension View {
    func phaseAnimator<Phases: Sequence, Content: View>(
        _ phases: Phases,
        trigger: some Equatable,
        content: @escaping (inout Content, Phases.Element) -> Content,
        animation: @escaping (Phases.Element) -> Animation?
    ) -> some View where Phases.Element: Equatable, Self == Content {
        guard let first = phases.first else { return AnyView(self) }
        var box = self
        return AnyView(content(&box, first))
    }

    func phaseAnimator<Phases: Sequence, Content: View>(
        _ phases: Phases,
        content: @escaping (inout Content, Phases.Element) -> Content,
        animation: @escaping (Phases.Element) -> Animation?
    ) -> some View where Phases.Element: Equatable, Self == Content {
        guard let first = phases.first else { return AnyView(self) }
        var box = self
        return AnyView(content(&box, first))
    }
}

// MARK: - 麦克风授权（AVAudioApplication 是 iOS 17；16 用 AVCaptureDevice 等价面）
enum FPMicPermission {
    enum Status: Equatable { case granted, denied, undetermined }

    static var recordPermission: Status {
        if #available(iOS 17.0, *) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return .granted
            case .denied: return .denied
            @unknown default: return .undetermined
            }
        } else {
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: return .granted
            case .denied, .restricted: return .denied
            default: return .undetermined
            }
        }
    }

    static func requestRecordPermission() async -> Bool {
        if #available(iOS 17.0, *) {
            return await AVAudioApplication.requestRecordPermission()
        } else {
            return await AVCaptureDevice.requestAccess(for: .audio)
        }
    }
}

// MARK: - hoverEffect / contentShape(style:)（iOS 17）：16 直通。HoverEffect 类型本身 16.0 就有。
public struct FPContentShapeStyle {
    public static let hoverEffect = FPContentShapeStyle()
    public static let interactive = FPContentShapeStyle()
}
extension View {
    func contentShape<S: Shape>(_ shape: S, style: FPContentShapeStyle) -> some View { contentShape(shape) }
    func hoverEffect(_ effect: HoverEffect = .automatic, options: FPHoverEffectOptions? = nil) -> some View { self }
}
public struct FPHoverEffectOptions: OptionSet {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
}

// MARK: - scrollIndicatorsFlash（iOS 17）：16 直通
extension View {
    func scrollIndicatorsFlash(trigger: some Equatable) -> some View { self }
}
