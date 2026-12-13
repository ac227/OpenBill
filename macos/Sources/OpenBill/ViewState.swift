import SwiftUI

/// A macro-free replacement for SwiftUI's `@State`.
///
/// The `State` attribute is implemented as an attached macro in the macOS 27
/// SDK, and the `SwiftUIMacros` plugin is only shipped with Xcode. Building
/// with the Command Line Tools alone therefore fails when using `@State`.
///
/// `ViewState` wraps the plain `State` property wrapper and forwards the
/// dynamic-property registration to it, which is what gives SwiftUI a storage
/// slot for the value. The attribute form (`@ViewState var x = 0`) works like
/// `@State`: reads and writes go through `wrappedValue`, and `$x` produces a
/// `Binding`.
@propertyWrapper
struct ViewState<Value>: DynamicProperty {
    private var storage: State<Value>

    init(wrappedValue: Value) {
        storage = State(wrappedValue: wrappedValue)
    }

    init(initialValue: Value) {
        storage = State(wrappedValue: initialValue)
    }

    init() where Value: ExpressibleByNilLiteral {
        storage = State(wrappedValue: nil)
    }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> {
        storage.projectedValue
    }

    static func _makeProperty<V>(
        in buffer: inout _DynamicPropertyBuffer,
        container: _GraphValue<V>,
        fieldOffset: Int,
        inputs: inout _GraphInputs
    ) {
        State<Value>._makeProperty(
            in: &buffer,
            container: container,
            fieldOffset: fieldOffset,
            inputs: &inputs
        )
    }
}
