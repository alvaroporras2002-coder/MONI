# MONI para iPhone

MONI organiza cada pago en colones o dólares, con gastos fijos, porcentajes sobre el remanente, ingresos extra, metas, deudas y reportes. La aplicación es gratuita y todas las funciones están disponibles desde el mismo perfil.

## Abrir MONI

**Para instalar MONI en tu iPhone desde una Mac**

1. [Descargá el proyecto de Xcode](https://github.com/alvaroporras2002-coder/MONI/archive/refs/heads/main.zip), descomprimilo y abrí **`MONI.xcodeproj`** con Xcode 16 o posterior.
2. En el target **MONI**, abrí **Signing & Capabilities** y elegí tu equipo de Apple. Para probar la app en tu propio dispositivo podés usar tu **Personal Team**.
3. Conectá tu iPhone, seleccionalo como destino y tocá **⌘R**. Cuando termine la instalación, podés abrir MONI desde su icono.

**Para abrir MONI en un simulador de iPhone en una Mac**

- Desde Xcode, elegí un simulador con iOS 17 o posterior y tocá **⌘R**.
- También podés bajar **MONI-simulador-iPhone** de una [ejecución exitosa](https://github.com/alvaroporras2002-coder/MONI/actions/workflows/iphone.yml). Descomprimí `MONI-simulator.zip`, iniciá un simulador en Xcode y ejecutá estos comandos desde la carpeta que contiene `MONI.app`:

  ```sh
  xcrun simctl install booted MONI.app
  xcrun simctl launch booted com.alvaroporras.moni
  ```

La página de GitHub muestra el código y esta guía. La descarga de simulador es para macOS. La instalación en un iPhone físico requiere una compilación firmada por Apple.

El proyecto usa frameworks de Apple y un paquete Swift local. Los movimientos se guardan en el iPhone y se registran manualmente. Desde Configuración se puede exportar o restaurar un respaldo JSON, configurar Face ID o el código del dispositivo y elegir el tema y los recordatorios.

## Recorrido de verificación

- Registrá un pago de ₡180.000 con destinos fijos de ₡110.000, ₡25.000, ₡20.000, ₡10.000 y ₡20.000 en ese orden. La última fila muestra ₡15.000 reservados y un faltante de ₡5.000. Registrá el pago real desde la fila y revisá Movimientos.
- Creá una deuda y una meta en CRC. Registrá un ingreso extra y probá las tres estrategias. Revisá y confirmá antes de guardar el reparto.
- Simulá aportes desde una deuda con tasa registrada. Cambiá el tema a Oscuro, exportá un resumen PDF o CSV y probá guardar y restaurar un respaldo.
- Ejecutá `swift test --package-path MoniCore` para probar el reparto y la proyección de deuda. La verificación de GitHub compila y abre MONI en un simulador de iPhone.

MONI incluye guías educativas. Las simulaciones usan datos y supuestos ingresados por la persona.
