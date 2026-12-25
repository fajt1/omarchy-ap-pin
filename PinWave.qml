import QtQuick
import QtQuick.Shapes

// The bar icon while not pinned: a pin sending Wi-Fi waves. Pinning takes the
// waves away and leaves the plain pin.
Item {
  id: root

  property real iconSize: 12
  property color color: "white"

  width: iconSize
  height: iconSize

  // Drawn to fill a 21-unit box.
  Shape {
    width: 21
    height: 21
    scale: root.iconSize / 21
    transformOrigin: Item.TopLeft
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      strokeColor: root.color
      strokeWidth: 2.2
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathSvg { path: "M2.7,4.3A11,11 0 0 1 18.3,4.3M5.7,7.3A6.8,6.8 0 0 1 15.3,7.3" }
    }
    ShapePath {
      strokeColor: "transparent"
      fillColor: root.color
      PathSvg { path: "M12.9,14.8V10H13.5V8.6H7.5V10H8.1V14.8L6.9,16V17.4H9.7V21.1H11.3V17.4H14.1V16Z" }
    }
  }
}
