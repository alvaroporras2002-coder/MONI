# MONI para iPhone

MONI organiza cada pago en colones o dólares, con gastos fijos, porcentajes sobre el remanente, ingresos extra, metas, deudas y reportes. La aplicación es gratuita y todas las funciones están disponibles desde el mismo perfil.

## Ejecutar

1. Abrí `MONI.xcodeproj` con Xcode 16 o posterior en macOS.
2. Seleccioná el esquema **MONI** y un simulador de iPhone con iOS 17 o posterior.
3. Ejecutá con **⌘R**. Para usar un iPhone físico, seleccioná tu equipo de firma en **Signing & Capabilities** en el target MONI.

El proyecto usa frameworks de Apple y un paquete Swift local. Los movimientos se guardan en el iPhone y se registran manualmente. Desde Configuración se puede exportar o restaurar un respaldo JSON, configurar Face ID o el código del dispositivo y elegir el tema y los recordatorios.

## Recorrido de verificación

- Registrá un pago de ₡180.000 con destinos fijos de ₡110.000, ₡25.000, ₡20.000, ₡10.000 y ₡20.000 en ese orden. La última fila muestra ₡15.000 reservados y un faltante de ₡5.000. Registrá el pago real desde la fila y revisá Movimientos.
- Creá una deuda y una meta en CRC. Registrá un ingreso extra y probá las tres estrategias. Revisá y confirmá antes de guardar el reparto.
- Simulá aportes desde una deuda con tasa registrada. Cambiá el tema a Oscuro, exportá un resumen PDF o CSV y probá guardar y restaurar un respaldo.
- Ejecutá `swift test --package-path MoniCore` para probar el reparto y la proyección de deuda. La verificación de GitHub compila y abre MONI en un simulador de iPhone.

MONI incluye guías educativas. Las simulaciones usan datos y supuestos ingresados por la persona.
