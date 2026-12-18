enum GridLineColor: String, CaseIterable {
    case blue = "Blue", white = "White", black = "Black", red = "Red"

    func applying(to style: GridStyle) -> GridStyle {
        var result = style
        switch self {
        case .blue: (result.red, result.green, result.blue) = (0, 0.53, 1)
        case .white: (result.red, result.green, result.blue) = (1, 1, 1)
        case .black: (result.red, result.green, result.blue) = (0, 0, 0)
        case .red: (result.red, result.green, result.blue) = (1, 0, 0)
        }
        return result
    }
}
