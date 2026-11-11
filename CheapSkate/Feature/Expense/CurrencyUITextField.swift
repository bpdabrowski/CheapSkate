//
//  CurrencyUITextField.swift
//  CheapSkate
//
//  Created by Brendyn Dabrowski on 12/31/22.
//

import UIKit
import SwiftUI
import ComposableArchitecture

class CurrencyUITextField: UITextField {
    
    @Binding private var value: Double
    private let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.maximumFractionDigits = 2
        return formatter
    }()
    
    init(value: Binding<Double>) {
        self._value = value
        super.init(frame: .zero)
        // Start from the bound value so editing an existing amount doesn't reset it to zero.
        text = currency(from: Decimal(value.wrappedValue))
        setupViews()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func willMove(toSuperview newSuperview: UIView?) {
        addTarget(self, action: #selector(editingChanged), for: .editingChanged)
        addTarget(self, action: #selector(resetSelection), for: .allTouchEvents)
        keyboardType = .numberPad
        textAlignment = .left
        sendActions(for: .editingChanged)
    }
    
    override func didMoveToWindow() {
        super.didMoveToWindow()
        focusWhenVisible()
    }
    
    /// Shows the keyboard once the field is on screen. When the field reappears through a navigation
    /// transition (e.g. popping back from history), UIKit restores it as first responder mid-transition and
    /// SwiftUI's keyboard avoidance misses that keyboard, leaving the field behind it. So after the
    /// transition finishes we hand the keyboard back once, which re-announces it to SwiftUI.
    func focusWhenVisible() {
        guard window != nil, !isFirstResponder else { return }
        guard let transitionCoordinator = owningViewController?.transitionCoordinator else {
            becomeFirstResponder()
            return
        }
        let queued = transitionCoordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self, self.window != nil else { return }
            if self.isFirstResponder {
                self.resignFirstResponder()
            }
            self.becomeFirstResponder()
        }
        if !queued {
            becomeFirstResponder()
        }
    }
    
    private var owningViewController: UIViewController? {
        var responder = next
        while let current = responder {
            if let viewController = current as? UIViewController {
                return viewController
            }
            responder = current.next
        }
        return nil
    }
    
    override func deleteBackward() {
        text = textValue.digits.dropLast().string
        sendActions(for: .editingChanged)
    }
    
    private func setupViews() {
        tintColor = .clear
        font = .systemFont(ofSize: 60, weight: .regular)
        adjustsFontSizeToFitWidth = true
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }
    
    @objc private func editingChanged() {
        text = currency(from: decimal)
        resetSelection()
        value = round(doubleValue * 100) / 100.0
    }
    
    @objc private func resetSelection() {
        selectedTextRange = textRange(from: endOfDocument, to: endOfDocument)
    }
    
    private var textValue: String {
        return text ?? ""
    }

    private var doubleValue: Double {
      return (decimal as NSDecimalNumber).doubleValue
    }

    private var decimal: Decimal {
      return textValue.decimal / pow(10, formatter.maximumFractionDigits)
    }
    
    private func currency(from decimal: Decimal) -> String {
        return formatter.string(for: decimal) ?? ""
    }
}

extension StringProtocol where Self: RangeReplaceableCollection {
    var digits: Self { filter (\.isWholeNumber) }
}

extension String {
    var decimal: Decimal { Decimal(string: digits) ?? 0 }
}

extension LosslessStringConvertible {
    var string: String { .init(self) }
}
