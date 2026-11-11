//
//  CurrencyTextField.swift
//  CheapSkate
//
//  Created by Brendyn Dabrowski on 12/31/22.
//

import SwiftUI
import ComposableArchitecture

@MainActor
struct CurrencyTextField: UIViewRepresentable {
    
    typealias UIViewType = CurrencyUITextField
    
    let value: Binding<Double>
    
    init(value: Binding<Double>) {
        self.value = value
    }
    
    func makeUIView(context: Context) -> CurrencyUITextField {
        return CurrencyUITextField(value: value)
    }
    
    func updateUIView(_ uiView: CurrencyUITextField, context: Context) {
        if value.wrappedValue == 0 {
            uiView.text = 0.00.currency
            uiView.tintColor = .systemMint
        }
        
        uiView.focusWhenVisible()
    }
}
