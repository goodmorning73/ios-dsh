// ObservableCompat.swift — Observation 语义在 ObservableObject 上的近似层
//
// fish-pocket 上游依赖 iOS 17 Observation 的三件事:
//  1. 视图读 `app.fishPocket.x` 时嵌套变化触发刷新 → AppModel.fpForwardChild 把子模型
//     的 objectWillChange 汇总转发给自己(去重, token 由 AppModel 保管)。
//  2. `@Bindable`: body 局部 `@Bindable var x = ...` → 本文件同名包装器(动态成员 Binding);
//     struct 成员位置已批量改写为 @ObservedObject。
//  3. `withObservationTracking{...}onChange:{...}` 自注册循环 → 逐处改为 fpObserve 订阅。
import SwiftUI
import Combine

// MARK: - 1. 子模型变更 → AppModel 转发

/// 迁移脚本给所有 ObservableObject 模型类附加此一致性。
protocol FPPublishesChanges: AnyObject {
    func fpSubscribeWillChange(_ body: @escaping () -> Void) -> AnyCancellable?
}

extension FPPublishesChanges where Self: ObservableObject, ObjectWillChangePublisher == ObservableObjectPublisher {
    func fpSubscribeWillChange(_ body: @escaping () -> Void) -> AnyCancellable? {
        objectWillChange.sink { _ in body() }
    }
}

extension AppModel {
    /// 把子 observable 的变更并进 AppModel 的 objectWillChange。同一实例只接一次。
    func fpForwardChild(_ model: Any) {
        guard let child = model as? FPPublishesChanges else { return }
        let id = ObjectIdentifier(child)
        guard !fpForwardedIDs.contains(id) else { return }
        fpForwardedIDs.insert(id)
        if let token = child.fpSubscribeWillChange({ [weak self] in
            self?.objectWillChange.send()
        }) {
            fpForwardTokens.append(token)
        }
    }
}

// MARK: - 2. Bindable 替身(body 局部场景)

/// 近似版 @Bindable: 引用透传 + `$x.prop` 动态成员 Binding。
/// 视图刷新依赖对象自身的 @ObservedObject 持有或 AppModel 转发。
@propertyWrapper
struct Bindable<Value: AnyObject> {
    var wrappedValue: Value
    init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    var projectedValue: BindableProjection<Value> { BindableProjection(wrapped: wrappedValue) }
}

@dynamicMemberLookup
struct BindableProjection<Value: AnyObject> {
    let wrapped: Value
    subscript<Property>(dynamicMember keyPath: ReferenceWritableKeyPath<Value, Property>) -> Binding<Property> {
        Binding(get: { wrapped[keyPath: keyPath] }, set: { wrapped[keyPath: keyPath] = $0 })
    }
}

// MARK: - 3. 观察循环工具

final class FPObserverTokens {
    private(set) var tokens = [AnyCancellable]()
    func add(_ t: AnyCancellable) { tokens.append(t) }
}

/// 粗化重放: 目标每次 willChange 后异步重跑一次 body(调用方自带幂等 guard)。
func fpObserve(_ target: AnyObject?, _ tokens: FPObserverTokens, _ body: @escaping () -> Void) {
    guard let child = target as? FPPublishesChanges,
          let token = child.fpSubscribeWillChange({
              Task { @MainActor in body() }
          }) else { return }
    tokens.add(token)
}
