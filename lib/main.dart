import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';

import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(const CastilloAzulApp());
}

const uidAdministradora = '2tdLumsS5gMCwnoxXsGZVQUnpGq1';
const azul = Color(0xFF0866F5);
const celeste = Color(0xFFEAF3FF);

const categorias = [
  'Abarrotes',
  'Bebidas',
  'Limpieza',
  'Higiene',
  'Congelados',
  'Otros',
];

String dinero(num valor) {
  return '\$${valor.round().toString().replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'),
        (_) => '.',
      )}';
}

IconData iconoCategoria(String categoria) {
  switch (categoria) {
    case 'Abarrotes':
      return Icons.shopping_basket_outlined;
    case 'Bebidas':
      return Icons.local_drink_outlined;
    case 'Limpieza':
      return Icons.cleaning_services_outlined;
    case 'Higiene':
      return Icons.spa_outlined;
    case 'Congelados':
      return Icons.ac_unit;
    default:
      return Icons.inventory_2_outlined;
  }
}

void mostrarMensaje(BuildContext context, String mensaje) {
  if (!context.mounted) return;

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(mensaje)),
    );
}

// ==================================================
// MODELO DE PRODUCTOS
// ==================================================

class Producto {
  Producto({
    this.id = '',
    required this.nombre,
    required this.categoria,
    required this.codigo,
    this.marca = '',
    this.variedad = '',
    this.contenido = '',
    this.imagenUrl = '',
    this.precio = 0,
    this.precioAnterior,
    this.precioModificadoPor = '',
    this.precioModificadoEn,
  });

  final String id;
  final String nombre;
  final String categoria;
  final String codigo;
  final String marca;
  final String variedad;
  final String contenido;
  final String imagenUrl;
  final double precio;

  final double? precioAnterior;
  final String precioModificadoPor;
  final DateTime? precioModificadoEn;

  String get titulo {
    final partes = <String>[nombre];

    if (variedad.isNotEmpty &&
        !nombre.toLowerCase().contains(variedad.toLowerCase())) {
      partes.add(variedad);
    }

    if (contenido.isNotEmpty &&
        !nombre.toLowerCase().contains(contenido.toLowerCase())) {
      partes.add(contenido);
    }

    return partes.join(' · ');
  }

  factory Producto.desdeDocumento(
    QueryDocumentSnapshot<Map<String, dynamic>> documento,
  ) {
    final d = documento.data();

    return Producto(
      id: documento.id,
      nombre: (d['nombre'] ?? '').toString(),
      categoria: (d['categoria'] ?? 'Otros').toString(),
      codigo: (d['codigo'] ?? '').toString(),
      marca: (d['marca'] ?? '').toString(),
      variedad: (d['variedad'] ?? '').toString(),
      contenido: (d['contenido'] ?? '').toString(),
      imagenUrl: (d['imagenUrl'] ?? '').toString(),
      precio: (d['precio'] as num?)?.toDouble() ?? 0,
      precioAnterior:
          (d['precioAnterior'] as num?)?.toDouble(),
      precioModificadoPor:
          (d['precioModificadoPor'] ?? '').toString(),
      precioModificadoEn: d['precioModificadoEn'] is Timestamp
          ? (d['precioModificadoEn'] as Timestamp).toDate()
          : null,
    );
  }

  Map<String, dynamic> paraFirestore() {
    return {
      'nombre': nombre,
      'categoria': categoria,
      'codigo': codigo,
      'marca': marca,
      'variedad': variedad,
      'contenido': contenido,
      'imagenUrl': imagenUrl,
      'precio': precio,
    };
  }
}

class LineaVenta {
  LineaVenta(this.producto, {this.cantidad = 1});

  Producto producto;
  int cantidad;
}

// ==================================================
// SERVICIO FIREBASE
// ==================================================

class ServicioInventario {
  static final FirebaseFirestore db = FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> get productos {
    return db.collection('productos');
  }

  static Stream<List<Producto>> escucharProductos() {
    return productos.snapshots().map((snapshot) {
      final lista =
          snapshot.docs.map(Producto.desdeDocumento).toList();

      lista.sort(
        (a, b) => a.nombre.toLowerCase().compareTo(
              b.nombre.toLowerCase(),
            ),
      );

      return lista;
    });
  }

  static Future<void> guardarProducto(
    Producto nuevo, {
    Producto? anterior,
  }) async {
    final usuario = FirebaseAuth.instance.currentUser;

    if (usuario == null || usuario.uid != uidAdministradora) {
      throw Exception(
        'No tienes autorización para guardar productos.',
      );
    }

    final referencia = anterior == null
        ? productos.doc()
        : productos.doc(anterior.id);

    final datos = nuevo.paraFirestore();

    datos['modificadoPorUid'] = usuario.uid;
    datos['modificadoPor'] =
        usuario.email ?? 'Administradora';
    datos['modificadoEn'] = FieldValue.serverTimestamp();

    if (anterior == null) {
      datos['creadoPorUid'] = usuario.uid;
      datos['creadoEn'] = FieldValue.serverTimestamp();
    }

    if (anterior != null && anterior.precio != nuevo.precio) {
      datos['precioAnterior'] = anterior.precio;
      datos['precioModificadoPorUid'] = usuario.uid;

      // Se reemplazará por el nombre real de la cuenta
      // cuando habilitemos a los trabajadores.
      datos['precioModificadoPor'] = 'Jessica';

      datos['precioModificadoEn'] =
          FieldValue.serverTimestamp();
    }

    await referencia.set(
      datos,
      SetOptions(merge: true),
    );
  }

  static Future<void> eliminarProducto(Producto producto) async {
    final usuario = FirebaseAuth.instance.currentUser;

    if (usuario == null || usuario.uid != uidAdministradora) {
      throw Exception('No tienes autorización.');
    }

    await productos.doc(producto.id).delete();
  }
}

// ==================================================
// APLICACIÓN Y AUTENTICACIÓN
// ==================================================

class CastilloAzulApp extends StatefulWidget {
  const CastilloAzulApp({super.key});

  @override
  State<CastilloAzulApp> createState() =>
      _CastilloAzulAppState();
}

class _CastilloAzulAppState extends State<CastilloAzulApp> {
  bool oscuro = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        physics: const ClampingScrollPhysics(),
        overscroll: false,
      ),
      title: 'Castillo Azul',
      debugShowCheckedModeBanner: false,
      themeMode: oscuro ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: azul),
        scaffoldBackgroundColor: const Color(0xFFF8FAFE),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: azul,
          brightness: Brightness.dark,
        ),
      ),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.connectionState ==
              ConnectionState.waiting) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }

          final usuario = snapshot.data;

          if (usuario != null &&
              usuario.uid == uidAdministradora) {
            return PantallaPrincipal(
              oscuro: oscuro,
              cambiarTema: (valor) {
                setState(() => oscuro = valor);
              },
            );
          }

          return const PantallaAcceso();
        },
      ),
    );
  }
}

class PantallaAcceso extends StatefulWidget {
  const PantallaAcceso({super.key});

  @override
  State<PantallaAcceso> createState() =>
      _PantallaAccesoState();
}

class _PantallaAccesoState extends State<PantallaAcceso> {
  final correo = TextEditingController();
  final contrasena = TextEditingController();

  bool mostrarContrasena = false;
  bool ingresando = false;

  @override
  void dispose() {
    correo.dispose();
    contrasena.dispose();
    super.dispose();
  }

  Future<void> iniciarSesion() async {
    if (correo.text.trim().isEmpty ||
        contrasena.text.isEmpty) {
      mostrarMensaje(context, 'Completa todos los campos.');
      return;
    }

    setState(() => ingresando = true);

    try {
      final credencial =
          await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: correo.text.trim(),
        password: contrasena.text,
      );

      if (credencial.user?.uid != uidAdministradora) {
        await FirebaseAuth.instance.signOut();

        if (!mounted) return;

        mostrarMensaje(
          context,
          'Esta cuenta no está autorizada.',
        );
      }
    } on FirebaseAuthException catch (error) {
      if (!mounted) return;

      String mensaje = 'No se pudo iniciar sesión.';

      if (error.code == 'invalid-credential' ||
          error.code == 'wrong-password' ||
          error.code == 'user-not-found') {
        mensaje = 'Correo o contraseña incorrectos.';
      } else if (error.code == 'network-request-failed') {
        mensaje = 'Revisa tu conexión a internet.';
      } else if (error.code == 'too-many-requests') {
        mensaje = 'Demasiados intentos. Prueba más tarde.';
      } else {
        mensaje = 'Error de acceso: ${error.code}';
      }

      mostrarMensaje(context, mensaje);
    } catch (_) {
      if (mounted) {
        mostrarMensaje(
          context,
          'Ocurrió un error al iniciar sesión.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => ingresando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 85,
                      height: 85,
                      decoration: BoxDecoration(
                        color: celeste,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: const Icon(
                        Icons.inventory_2_rounded,
                        size: 45,
                        color: azul,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  const Text(
                    'Castillo Azul',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'Control de inventario y ventas',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 40),
                  const Text(
                    'Iniciar sesión',
                    style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Ingresa tus datos para continuar.',
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 25),
                  TextField(
                    controller: correo,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Correo de administradora',
                      hintText: 'Correo registrado en Firebase',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: contrasena,
                    obscureText: !mostrarContrasena,
                    onSubmitted: (_) {
                      if (!ingresando) iniciarSesion();
                    },
                    decoration: InputDecoration(
                      labelText: 'Contraseña',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        onPressed: () {
                          setState(() {
                            mostrarContrasena =
                                !mostrarContrasena;
                          });
                        },
                        icon: Icon(
                          mostrarContrasena
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 25),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed:
                          ingresando ? null : iniciarSesion,
                      child: ingresando
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Text(
                              'Iniciar sesión',
                              style: TextStyle(fontSize: 16),
                            ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    '¿Todavía no tienes una cuenta?',
                    textAlign: TextAlign.center,
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              const PantallaRegistro(),
                        ),
                      );
                    },
                    child: const Text(
                      'Registrarse',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Acceso inicial de administradora. '
                    'El ingreso por RUT se habilitará posteriormente.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.grey,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ==================================================
// REGISTRO DE TRABAJADORES
// PENDIENTE DE ACTIVAR
// ==================================================

class PantallaRegistro extends StatefulWidget {
  const PantallaRegistro({super.key});

  @override
  State<PantallaRegistro> createState() =>
      _PantallaRegistroState();
}

class _PantallaRegistroState extends State<PantallaRegistro> {
  final nombre = TextEditingController();
  final apellido = TextEditingController();
  final rut = TextEditingController();
  final contrasena = TextEditingController();
  final confirmar = TextEditingController();
  final invitacion = TextEditingController();

  bool mostrarClave = false;

  @override
  void dispose() {
    nombre.dispose();
    apellido.dispose();
    rut.dispose();
    contrasena.dispose();
    confirmar.dispose();
    invitacion.dispose();
    super.dispose();
  }

  Widget campo(
    String titulo,
    TextEditingController controlador, {
    bool clave = false,
    String? ejemplo,
    IconData icono = Icons.person_outline,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: TextField(
        controller: controlador,
        obscureText: clave && !mostrarClave,
        decoration: InputDecoration(
          labelText: titulo,
          hintText: ejemplo,
          prefixIcon: Icon(icono),
          suffixIcon: clave
              ? IconButton(
                  onPressed: () {
                    setState(() {
                      mostrarClave = !mostrarClave;
                    });
                  },
                  icon: Icon(
                    mostrarClave
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                )
              : null,
        ),
      ),
    );
  }

  void intentarRegistro() {
    if (nombre.text.trim().isEmpty ||
        apellido.text.trim().isEmpty ||
        rut.text.trim().isEmpty ||
        contrasena.text.isEmpty ||
        confirmar.text.isEmpty ||
        invitacion.text.trim().isEmpty) {
      mostrarMensaje(context, 'Completa todos los campos.');
      return;
    }

    if (contrasena.text != confirmar.text) {
      mostrarMensaje(
        context,
        'Las contraseñas no coinciden.',
      );
      return;
    }

    mostrarMensaje(
      context,
      'El registro se habilitará cuando configuremos '
      'las invitaciones y los permisos de trabajadores.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Crear cuenta')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.person_add_alt_1_rounded,
                    size: 65,
                    color: azul,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Únete a Castillo Azul',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Completa tus datos para crear tu cuenta.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 28),
                  campo('Nombre', nombre),
                  campo('Apellido', apellido),
                  campo(
                    'RUT',
                    rut,
                    ejemplo: '12.345.678-9',
                    icono: Icons.badge_outlined,
                  ),
                  campo(
                    'Contraseña',
                    contrasena,
                    clave: true,
                    icono: Icons.lock_outline,
                  ),
                  campo(
                    'Confirmar contraseña',
                    confirmar,
                    clave: true,
                    icono: Icons.lock_reset_outlined,
                  ),
                  campo(
                    'Código de invitación',
                    invitacion,
                    ejemplo:
                        'Código entregado por administración',
                    icono: Icons.vpn_key_outlined,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: intentarRegistro,
                      icon: const Icon(
                        Icons.person_add_outlined,
                      ),
                      label: const Text(
                        'Crear cuenta',
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                  const SizedBox(height: 15),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      '¿Ya tienes una cuenta? Iniciar sesión',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ==================================================
// VENTANA SEGURA PARA INGRESAR CÓDIGO
// ==================================================

class DialogoCodigo extends StatefulWidget {
  const DialogoCodigo({super.key});

  @override
  State<DialogoCodigo> createState() => _DialogoCodigoState();
}

class _DialogoCodigoState extends State<DialogoCodigo> {
  final controlador = TextEditingController();

  @override
  void dispose() {
    controlador.dispose();
    super.dispose();
  }

  void continuar() {
    final codigo = controlador.text.trim();

    if (codigo.isEmpty) {
      mostrarMensaje(
        context,
        'Ingresa un código de barras.',
      );
      return;
    }

    FocusScope.of(context).unfocus();

    Navigator.of(context).pop(codigo);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Código de barras'),
      content: TextField(
        controller: controlador,
        autofocus: false,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(
          hintText: 'Ingresa el código',
          prefixIcon: Icon(Icons.qr_code),
        ),
        onSubmitted: (_) => continuar(),
      ),
      actions: [
        TextButton(
          onPressed: () {
            FocusScope.of(context).unfocus();
            Navigator.of(context).pop();
          },
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: continuar,
          child: const Text('Continuar'),
        ),
      ],
    );
  }
}

// ==================================================
// PANTALLA PRINCIPAL
// ==================================================

class PantallaPrincipal extends StatefulWidget {
  const PantallaPrincipal({
    super.key,
    required this.oscuro,
    required this.cambiarTema,
  });

  final bool oscuro;
  final ValueChanged<bool> cambiarTema;

  @override
  State<PantallaPrincipal> createState() =>
      _PantallaPrincipalState();
}

class _PantallaPrincipalState extends State<PantallaPrincipal> {
  int pagina = 0;
  String? categoriaAbierta;
  String filtro = '';

  final List<LineaVenta> venta = [];

  List<Producto> productos = [];
  bool cargandoProductos = true;
  String? errorProductos;

  late final Stream<List<Producto>> flujoProductos;

  bool consultandoCodigo = false;

  @override
  void initState() {
    super.initState();

    // La conexión se crea una sola vez.
    flujoProductos = ServicioInventario.escucharProductos();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Producto>>(
      stream: flujoProductos,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          productos = snapshot.data!;
          cargandoProductos = false;
          errorProductos = null;

          final ids = productos.map((p) => p.id).toSet();

          venta.removeWhere(
            (linea) => !ids.contains(linea.producto.id),
          );

          for (final linea in venta) {
            for (final producto in productos) {
              if (producto.id == linea.producto.id) {
                linea.producto = producto;
                break;
              }
            }
          }
        } else if (snapshot.hasError) {
          cargandoProductos = false;
          errorProductos = snapshot.error.toString();
        }

        return Scaffold(
          appBar: AppBar(
            title: const Row(
              children: [
                Icon(Icons.qr_code_scanner, color: azul),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Castillo Azul',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              PopupMenuButton<String>(
                onSelected: (opcion) async {
                  if (opcion == 'tema') {
                    widget.cambiarTema(!widget.oscuro);
                  } else if (opcion == 'salir') {
                    await FirebaseAuth.instance.signOut();
                  } else if (opcion == 'admin') {
                    if (!mounted) return;

                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            const PanelAdministracion(),
                      ),
                    );
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'tema',
                    child: Text(
                      widget.oscuro
                          ? 'Modo claro'
                          : 'Modo oscuro',
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'admin',
                    child: Text('Administración'),
                  ),
                  const PopupMenuItem(
                    value: 'salir',
                    child: Text('Cerrar sesión'),
                  ),
                ],
              ),
            ],
          ),
          body: cargandoProductos
              ? const Center(
                  child: CircularProgressIndicator(),
                )
              : errorProductos != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No se pudo cargar el inventario:\n'
                          '$errorProductos',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : IndexedStack(
                      index: pagina,
                      children: [
                        inicio(),
                        pantallaVenta(),
                        pantallaProductos(),
                      ],
                    ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: pagina,
            onDestinationSelected: (indice) {
              setState(() {
                pagina = indice;
                categoriaAbierta = null;
                filtro = '';
              });
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                label: 'Inicio',
              ),
              NavigationDestination(
                icon: Icon(Icons.shopping_cart_outlined),
                label: 'Venta',
              ),
              NavigationDestination(
                icon: Icon(Icons.inventory_2_outlined),
                label: 'Productos',
              ),
            ],
          ),
        );
      },
    );
  }

  void irAProductos({String? categoria}) {
    setState(() {
      pagina = 2;
      categoriaAbierta = categoria;
      filtro = '';
    });
  }

  void irAVenta() {
    setState(() => pagina = 1);
  }

  Widget acceso(
    IconData icono,
    String titulo,
    String subtitulo,
    VoidCallback accion,
  ) {
    return Card(
      color: Theme.of(context).brightness == Brightness.dark
          ? null
          : celeste,
      child: ListTile(
        contentPadding: const EdgeInsets.all(12),
        leading: Icon(
          icono,
          color: azul,
          size: 32,
        ),
        title: Text(
          titulo,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(subtitulo),
        trailing: const Icon(Icons.chevron_right),
        onTap: accion,
      ),
    );
  }

  Widget inicio() {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness ==
                    Brightness.dark
                ? Theme.of(context).cardColor
                : celeste,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'RESUMEN DE TU CATÁLOGO',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _resumen(
                      Icons.inventory_2_outlined,
                      '${productos.length}',
                      'Productos registrados',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _resumen(
                      Icons.grid_view_outlined,
                      '${categorias.length}',
                      'Categorías',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 25),
        const Text(
          '¿Qué deseas hacer?',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        acceso(
          Icons.qr_code_scanner,
          'Registrar producto',
          'Con cámara o manualmente',
          opcionesRegistro,
        ),
        acceso(
          Icons.shopping_cart_outlined,
          'Nueva venta',
          'Escanear productos y calcular el total',
          irAVenta,
        ),
      ],
    );
  }

  Widget _resumen(
    IconData icono,
    String numero,
    String descripcion,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, color: azul),
          const SizedBox(height: 10),
          Text(
            numero,
            style: const TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            descripcion,
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  // ==================================================
  // REGISTRO DE PRODUCTOS
  // ==================================================

  void opcionesRegistro() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (hoja) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Registrar producto',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(hoja);
                    registrarPorCodigo();
                  },
                  icon: const Icon(
                    Icons.camera_alt_outlined,
                  ),
                  label: const Text(
                    'Registrar con cámara',
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(hoja);
                    registrarPorCodigo(camara: false);
                  },
                  icon: const Icon(Icons.keyboard),
                  label: const Text(
                    'Buscar por código',
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(hoja);
                    formulario();
                  },
                  icon: const Icon(Icons.edit_note),
                  label: const Text(
                    'Registrar manualmente',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<String?> pedirCodigo() async {
    // El controlador ahora pertenece al diálogo.
    // Se libera cuando el diálogo realmente se destruye.
    return showDialog<String>(
      context: context,
      builder: (_) => const DialogoCodigo(),
    );
  }

  Future<String?> escanearCamara() {
    return Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const PantallaCamara(),
      ),
    );
  }

  Future<void> registrarPorCodigo({
    bool camara = true,
  }) async {
    if (consultandoCodigo) return;

    try {
      final codigo = camara
          ? await escanearCamara()
          : await pedirCodigo();

      if (!mounted ||
          codigo == null ||
          codigo.trim().isEmpty) {
        return;
      }

      for (final producto in productos) {
        if (producto.codigo == codigo.trim()) {
          mostrarMensaje(
            context,
            'Este producto ya está registrado.',
          );

          await formulario(original: producto);
          return;
        }
      }

      await consultarProducto(codigo.trim());
    } catch (error) {
      if (mounted) {
        mostrarMensaje(
          context,
          'No se pudo procesar el código: $error',
        );
      }
    }
  }

  String _texto(dynamic valor) {
    return valor is String ? valor.trim() : '';
  }

  String _categoriaAutomatica(
    Map<String, dynamic> datos,
  ) {
    final contenido = [
      datos['categories'],
      datos['product_name'],
      datos['generic_name'],
    ].map(_texto).join(' ').toLowerCase();

    if (RegExp(
      r'bebida|agua|water|drink|juice|soda|cola',
    ).hasMatch(contenido)) {
      return 'Bebidas';
    }

    if (RegExp(
      r'limpieza|detergente|cleaning|desinfectante',
    ).hasMatch(contenido)) {
      return 'Limpieza';
    }

    if (RegExp(
      r'higiene|shampoo|jabón|jabon|toilet',
    ).hasMatch(contenido)) {
      return 'Higiene';
    }

    if (RegExp(
      r'congelad|frozen|helado',
    ).hasMatch(contenido)) {
      return 'Congelados';
    }

    return contenido.isEmpty ? 'Otros' : 'Abarrotes';
  }

  String _variedadAutomatica(
    Map<String, dynamic> datos,
  ) {
    final contenido = [
      datos['product_name'],
      datos['generic_name'],
      datos['categories'],
    ].map(_texto).join(' ').toLowerCase();

    if (RegExp(
      r'semi[ -]?gasificad',
    ).hasMatch(contenido)) {
      return 'Semigasificada';
    }

    if (contenido.contains('sin gas')) {
      return 'Sin gas';
    }

    if (contenido.contains('con gas')) {
      return 'Gasificada';
    }

    return '';
  }

  Future<void> consultarProducto(String codigo) async {
    if (consultandoCodigo) return;

    setState(() => consultandoCodigo = true);

    Producto propuesta = Producto(
      nombre: '',
      categoria: 'Otros',
      codigo: codigo,
    );

    // Mostrar carga sin bloquear el hilo principal.
    // La consulta tiene tiempo máximo de espera.
    bool dialogoVisible = false;

    try {
      if (!mounted) return;

      dialogoVisible = true;

      // Se muestra después de cerrar la ventana del código.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !consultandoCodigo) return;

        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogo) {
            return const PopScope(
              canPop: false,
              child: AlertDialog(
                content: Row(
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(width: 20),
                    Expanded(
                      child: Text(
                        'Buscando información del producto...',
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      });

      final respuesta = await http
          .get(
            Uri.https(
              'world.openfoodfacts.org',
              '/api/v2/product/$codigo.json',
            ),
            headers: {
              'User-Agent': 'CastilloAzul/1.0 (Flutter)',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (respuesta.statusCode == 200) {
        final resultado = jsonDecode(respuesta.body);

        if (resultado is Map &&
            resultado['status'] == 1 &&
            resultado['product'] is Map) {
          final datos = Map<String, dynamic>.from(
            resultado['product'] as Map,
          );

          final nombreEs =
              _texto(datos['product_name_es']);

          final imagenFrontal =
              _texto(datos['image_front_url']);

          propuesta = Producto(
            nombre: nombreEs.isNotEmpty
                ? nombreEs
                : _texto(datos['product_name']),
            categoria: _categoriaAutomatica(datos),
            codigo: codigo,
            marca: _texto(datos['brands']),
            variedad: _variedadAutomatica(datos),
            contenido: _texto(datos['quantity']),
            imagenUrl: imagenFrontal.isNotEmpty
                ? imagenFrontal
                : _texto(datos['image_url']),
          );
        } else if (mounted) {
          mostrarMensaje(
            context,
            'Producto no encontrado. '
            'Completa los datos manualmente.',
          );
        }
      } else if (mounted) {
        mostrarMensaje(
          context,
          'No se encontraron datos en internet. '
          'Puedes completar el producto manualmente.',
        );
      }
    } on TimeoutException {
      if (mounted) {
        mostrarMensaje(
          context,
          'La búsqueda tardó demasiado. '
          'Puedes completar los datos manualmente.',
        );
      }
    } catch (_) {
      if (mounted) {
        mostrarMensaje(
          context,
          'No se pudo consultar internet. '
          'Puedes registrar el producto manualmente.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => consultandoCodigo = false);

        // Cerrar la ventana de carga solamente
        // si es la ruta superior.
        if (dialogoVisible) {
          final navegador = Navigator.of(context);

          if (navegador.canPop()) {
            final ruta = ModalRoute.of(context);

            // Se cierra la ventana de carga mediante
            // el navegador raíz si está abierta.
            final raiz = Navigator.of(
              context,
              rootNavigator: true,
            );

            if (ruta?.isCurrent == false &&
                raiz.canPop()) {
              raiz.pop();
            }
          }
        }
      }
    }

    if (!mounted) return;

    // Permitir que finalice la animación del diálogo.
    await Future<void>.delayed(
      const Duration(milliseconds: 250),
    );

    if (!mounted) return;

    await formulario(precargado: propuesta);
  }

  Future<void> formulario({
    Producto? original,
    Producto? precargado,
  }) async {
    if (!mounted) return;

    final resultado = await Navigator.push<Producto>(
      context,
      MaterialPageRoute(
        builder: (_) => FormularioProducto(
          original: original,
          precargado: precargado,
          codigosOcupados: productos
              .where((p) => p.id != original?.id)
              .map((p) => p.codigo)
              .where((codigo) => codigo.isNotEmpty)
              .toSet(),
        ),
      ),
    );

    if (!mounted || resultado == null) return;

    try {
      await ServicioInventario.guardarProducto(
        resultado,
        anterior: original,
      );

      if (!mounted) return;

      setState(() {
        pagina = 2;
        categoriaAbierta = resultado.categoria;
        filtro = '';
      });

      mostrarMensaje(
        context,
        'Producto guardado correctamente.',
      );
    } catch (error) {
      if (mounted) {
        mostrarMensaje(
          context,
          'No se pudo guardar el producto: $error',
        );
      }
    }
  }

  Widget foto(
    Producto producto, {
    double lado = 52,
  }) {
    if (producto.imagenUrl.isEmpty) {
      return Icon(
        Icons.inventory_2_outlined,
        color: azul,
        size: lado * 0.65,
      );
    }

    return Image.network(
      producto.imagenUrl,
      width: lado,
      height: lado,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) {
        return Icon(
          Icons.inventory_2_outlined,
          color: azul,
          size: lado * 0.65,
        );
      },
    );
  }

  // ==================================================
  // ÚLTIMA ACTUALIZACIÓN DE PRECIO
  // ==================================================

  String fechaUltimoPrecio(DateTime? fecha) {
    if (fecha == null) {
      return 'Fecha pendiente';
    }

    final local = fecha.toLocal();

    const meses = [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ];

    String dos(int numero) {
      return numero.toString().padLeft(2, '0');
    }

    return '${local.day} de ${meses[local.month - 1]} '
        'de ${local.year}, '
        '${dos(local.hour)}:${dos(local.minute)} hrs.';
  }

  Widget informacionUltimoPrecio(Producto producto) {
    final tieneModificacion =
        producto.precioAnterior != null;

    final nombreModificador =
        producto.precioModificadoPor.trim().isEmpty
            ? 'Sin identificar'
            : producto.precioModificadoPor;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      borderRadius:
                          BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Precio anterior',
                          style: TextStyle(fontSize: 14),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            tieneModificacion
                                ? dinero(
                                    producto.precioAnterior!,
                                  )
                                : 'Sin registro',
                            style: TextStyle(
                              fontSize:
                                  tieneModificacion ? 23 : 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      borderRadius:
                          BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Precio actual',
                          style: TextStyle(fontSize: 14),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            dinero(producto.precio),
                            style: const TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.bold,
                              color: azul,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 12),
            const Text(
              'Última actualización de precio',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Icon(
                  Icons.person_outline,
                  size: 30,
                  color: azul,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Modificado por',
                        style: TextStyle(fontSize: 14),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tieneModificacion
                            ? nombreModificador
                            : 'Sin modificaciones',
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Icon(
                  Icons.calendar_month_outlined,
                  size: 30,
                  color: azul,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Fecha y hora',
                        style: TextStyle(fontSize: 14),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tieneModificacion
                            ? fechaUltimoPrecio(
                                producto.precioModificadoEn,
                              )
                            : 'Sin modificaciones',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> detalleProducto(Producto producto) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (detalle) {
          return Scaffold(
            appBar: AppBar(
              title: const Text(
                'Detalle del producto',
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () {
                    Navigator.pop(detalle);
                    formulario(original: producto);
                  },
                ),
              ],
            ),
            body: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Center(
                  child: foto(producto, lado: 160),
                ),
                const SizedBox(height: 18),
                Text(
                  producto.titulo,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 18),
                informacionUltimoPrecio(producto),
                const SizedBox(height: 20),
                ...{
                  'Marca': producto.marca,
                  'Variedad': producto.variedad,
                  'Contenido': producto.contenido,
                  'Código de barras': producto.codigo,
                  'Categoría': producto.categoria,
                }.entries.map(
                  (dato) => Card(
                    child: ListTile(
                      title: Text(dato.key),
                      subtitle: Text(
                        dato.value.isEmpty
                            ? 'Sin registrar'
                            : dato.value,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 15),
                OutlinedButton.icon(
                  onPressed: () async {
                    final confirmar =
                        await showDialog<bool>(
                      context: detalle,
                      builder: (dialogo) {
                        return AlertDialog(
                          title: const Text(
                            '¿Eliminar producto?',
                          ),
                          content: const Text(
                            'Se quitará del catálogo compartido.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () {
                                Navigator.pop(
                                  dialogo,
                                  false,
                                );
                              },
                              child: const Text('Cancelar'),
                            ),
                            FilledButton(
                              onPressed: () {
                                Navigator.pop(
                                  dialogo,
                                  true,
                                );
                              },
                              child: const Text('Eliminar'),
                            ),
                          ],
                        );
                      },
                    );

                    if (confirmar != true) return;

                    try {
                      await ServicioInventario
                          .eliminarProducto(producto);

                      if (detalle.mounted) {
                        Navigator.pop(detalle);
                      }
                    } catch (error) {
                      if (detalle.mounted) {
                        mostrarMensaje(
                          detalle,
                          'No se pudo eliminar: $error',
                        );
                      }
                    }
                  },
                  icon: const Icon(
                    Icons.delete_outline,
                  ),
                  label: const Text(
                    'Eliminar producto',
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ==================================================
  // CATEGORÍAS Y BÚSQUEDA
  // ==================================================

  Widget pantallaProductos() {
    if (categoriaAbierta != null) {
      return listadoCategoria(categoriaAbierta!);
    }

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Productos',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            IconButton(
              onPressed: buscarEnCatalogo,
              icon: const Icon(Icons.search),
            ),
          ],
        ),
        const Text('Selecciona una categoría'),
        const SizedBox(height: 15),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate:
              const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: 1.12,
          ),
          itemCount: categorias.length,
          itemBuilder: (_, indice) {
            final categoria = categorias[indice];

            final cantidad = productos
                .where((p) => p.categoria == categoria)
                .length;

            return Card(
              color: Theme.of(context).brightness ==
                      Brightness.dark
                  ? null
                  : celeste,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  irAProductos(categoria: categoria);
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      Icon(
                        iconoCategoria(categoria),
                        color: azul,
                        size: 31,
                      ),
                      const Spacer(),
                      Text(
                        categoria,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '$cantidad productos',
                        style: const TextStyle(
                          fontSize: 12,
                        ),
                      ),
                      const Align(
                        alignment: Alignment.bottomRight,
                        child: Icon(
                          Icons.chevron_right,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 15),
        FilledButton.icon(
          onPressed: opcionesRegistro,
          icon: const Icon(Icons.add),
          label: const Text(
            'Registrar producto',
          ),
        ),
      ],
    );
  }

  Widget listadoCategoria(String categoria) {
    final lista = productos.where((producto) {
      return producto.categoria == categoria &&
          producto.titulo.toLowerCase().contains(
                filtro.toLowerCase(),
              );
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: () {
                      setState(() {
                        categoriaAbierta = null;
                        filtro = '';
                      });
                    },
                    icon: const Icon(
                      Icons.arrow_back,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      categoria,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              TextField(
                key: ValueKey(categoria),
                onChanged: (valor) {
                  setState(() => filtro = valor);
                },
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText:
                      'Buscar en esta categoría',
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: lista.isEmpty
              ? const Center(
                  child: Text(
                    'Todavía no hay productos en esta categoría.',
                  ),
                )
              : ListView.builder(
                  itemCount: lista.length,
                  itemBuilder: (_, indice) {
                    final producto = lista[indice];

                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 5,
                      ),
                      child: ListTile(
                        onTap: () {
                          detalleProducto(producto);
                        },
                        leading: SizedBox(
                          width: 55,
                          child: foto(producto),
                        ),
                        title: Text(producto.titulo),
                        subtitle: Text(
                          dinero(producto.precio),
                        ),
                        trailing: const Icon(
                          Icons.chevron_right,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> buscarEnCatalogo() async {
    await showDialog<void>(
      context: context,
      builder: (_) => DialogoBuscarProducto(
        productos: productos,
        alSeleccionar: (producto) {
          detalleProducto(producto);
        },
      ),
    );
  }

  // ==================================================
  // CALCULADORA DE VENTAS
  // ==================================================

  void agregarAVenta(Producto producto) {
    setState(() {
      for (final linea in venta) {
        if (linea.producto.id == producto.id) {
          linea.cantidad++;

          mostrarMensaje(
            context,
            '${producto.nombre} agregado a la compra',
          );

          return;
        }
      }

      venta.add(LineaVenta(producto));
    });

    mostrarMensaje(
      context,
      '${producto.nombre} agregado a la compra',
    );
  }

  Future<void> escanearVenta({
    bool camara = true,
  }) async {
    final codigo = camara
        ? await escanearCamara()
        : await pedirCodigo();

    if (!mounted ||
        codigo == null ||
        codigo.isEmpty) {
      return;
    }

    for (final producto in productos) {
      if (producto.codigo == codigo) {
        agregarAVenta(producto);
        return;
      }
    }

    mostrarMensaje(
      context,
      'Producto no registrado. '
      'Agrégalo primero al catálogo.',
    );
  }

  double get totalVenta {
    return venta.fold<double>(
      0,
      (total, linea) =>
          total +
          linea.producto.precio * linea.cantidad,
    );
  }

  int get cantidadVenta {
    return venta.fold<int>(
      0,
      (total, linea) => total + linea.cantidad,
    );
  }

  Future<void> finalizarVenta() async {
    if (venta.isEmpty) return;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (dialogo) {
        return AlertDialog(
          title: const Text(
            'Finalizar cálculo',
          ),
          content: Text(
            'Total a cobrar: ${dinero(totalVenta)}\n\n'
            'El cobro se realiza fuera de Castillo Azul. '
            '¿Limpiar la compra?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogo, false);
              },
              child: const Text('Volver'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogo, true);
              },
              child: const Text('Nueva venta'),
            ),
          ],
        );
      },
    );

    if (confirmar == true && mounted) {
      setState(() => venta.clear());
    }
  }

  Widget pantallaVenta() {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'Venta',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness ==
                    Brightness.dark
                ? Theme.of(context).cardColor
                : celeste,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            children: [
              const Icon(
                Icons.qr_code_scanner,
                color: azul,
                size: 68,
              ),
              const SizedBox(height: 10),
              const Text(
                'Escanear productos',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Escanea los códigos de los productos '
                'que el cliente desea comprar.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => escanearVenta(),
                  icon: const Icon(
                    Icons.camera_alt_outlined,
                  ),
                  label: const Text(
                    'Abrir escáner',
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () {
                  escanearVenta(camara: false);
                },
                icon: const Icon(Icons.keyboard),
                label: const Text(
                  'Ingresar código manualmente',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Productos de la compra',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Text('$cantidadVenta productos'),
          ],
        ),
        const SizedBox(height: 12),
        if (venta.isEmpty)
          Container(
            padding: const EdgeInsets.all(35),
            decoration: BoxDecoration(
              border: Border.all(
                color: Colors.grey.shade300,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Column(
              children: [
                Icon(
                  Icons.shopping_basket_outlined,
                  color: Colors.grey,
                  size: 45,
                ),
                SizedBox(height: 8),
                Text(
                  'Todavía no has escaneado productos.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          )
        else
          ...venta.map((linea) {
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 45,
                      child: foto(
                        linea.producto,
                        lado: 45,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          Text(
                            linea.producto.titulo,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '${dinero(linea.producto.precio)} c/u',
                          ),
                          Text(
                            dinero(
                              linea.producto.precio *
                                  linea.cantidad,
                            ),
                            style: const TextStyle(
                              color: azul,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        setState(() {
                          linea.cantidad--;

                          if (linea.cantidad <= 0) {
                            venta.remove(linea);
                          }
                        });
                      },
                      icon: const Icon(
                        Icons.remove_circle_outline,
                      ),
                    ),
                    Text('${linea.cantidad}'),
                    IconButton(
                      onPressed: () {
                        setState(() {
                          linea.cantidad++;
                        });
                      },
                      icon: const Icon(
                        Icons.add_circle_outline,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 22),
        const Divider(),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Total a cobrar',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Text(
              dinero(totalVenta),
              style: const TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.bold,
                color: azul,
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),
        FilledButton.icon(
          onPressed:
              venta.isEmpty ? null : finalizarVenta,
          icon: const Icon(Icons.check),
          label: const Text(
            'Finalizar cálculo',
          ),
        ),
        if (venta.isNotEmpty)
          TextButton(
            onPressed: () {
              setState(() => venta.clear());
            },
            child: const Text(
              'Limpiar compra',
            ),
          ),
        const SizedBox(height: 8),
        const Text(
          'El cobro se realiza fuera de la aplicación. '
          'No se guardan ventas.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}

// ==================================================
// BÚSQUEDA EN CATÁLOGO
// ==================================================

class DialogoBuscarProducto extends StatefulWidget {
  const DialogoBuscarProducto({
    super.key,
    required this.productos,
    required this.alSeleccionar,
  });

  final List<Producto> productos;
  final ValueChanged<Producto> alSeleccionar;

  @override
  State<DialogoBuscarProducto> createState() =>
      _DialogoBuscarProductoState();
}

class _DialogoBuscarProductoState
    extends State<DialogoBuscarProducto> {
  final controlador = TextEditingController();

  @override
  void dispose() {
    controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final encontrados = widget.productos.where((producto) {
      final texto = [
        producto.nombre,
        producto.codigo,
        producto.marca,
        producto.variedad,
      ].join(' ').toLowerCase();

      return texto.contains(
        controlador.text.toLowerCase(),
      );
    }).toList();

    return AlertDialog(
      title: const Text('Buscar producto'),
      content: SizedBox(
        width: double.maxFinite,
        height: 320,
        child: Column(
          children: [
            TextField(
              controller: controlador,
              autofocus: false,
              onChanged: (_) {
                setState(() {});
              },
              decoration: const InputDecoration(
                hintText: 'Nombre o código',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: encontrados.length,
                itemBuilder: (_, indice) {
                  final producto = encontrados[indice];

                  return ListTile(
                    title: Text(producto.titulo),
                    subtitle: Text(
                      dinero(producto.precio),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      widget.alSeleccionar(producto);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

// ==================================================
// FORMULARIO DE PRODUCTOS
// ==================================================

class FormularioProducto extends StatefulWidget {
  const FormularioProducto({
    super.key,
    this.original,
    this.precargado,
    required this.codigosOcupados,
  });

  final Producto? original;
  final Producto? precargado;
  final Set<String> codigosOcupados;

  @override
  State<FormularioProducto> createState() =>
      _FormularioProductoState();
}

class _FormularioProductoState
    extends State<FormularioProducto> {
  late final TextEditingController nombre;
  late final TextEditingController marca;
  late final TextEditingController variedad;
  late final TextEditingController contenido;
  late final TextEditingController codigo;
  late final TextEditingController precio;
  late final TextEditingController imagen;

  late String categoria;

  @override
  void initState() {
    super.initState();

    final base = widget.original ?? widget.precargado;

    nombre = TextEditingController(
      text: base?.nombre ?? '',
    );

    marca = TextEditingController(
      text: base?.marca ?? '',
    );

    variedad = TextEditingController(
      text: base?.variedad ?? '',
    );

    contenido = TextEditingController(
      text: base?.contenido ?? '',
    );

    codigo = TextEditingController(
      text: base?.codigo ?? '',
    );

    imagen = TextEditingController(
      text: base?.imagenUrl ?? '',
    );

    precio = TextEditingController(
      text: base == null || base.precio == 0
          ? ''
          : base.precio.round().toString(),
    );

    categoria = categorias.contains(base?.categoria)
        ? base!.categoria
        : 'Otros';
  }

  @override
  void dispose() {
    nombre.dispose();
    marca.dispose();
    variedad.dispose();
    contenido.dispose();
    codigo.dispose();
    precio.dispose();
    imagen.dispose();
    super.dispose();
  }

  Widget campo(
    TextEditingController controlador,
    String titulo, {
    bool numero = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: controlador,
        keyboardType: numero
            ? const TextInputType.numberWithOptions(
                decimal: true,
              )
            : TextInputType.text,
        decoration: InputDecoration(
          labelText: titulo,
        ),
      ),
    );
  }

  void guardar() {
    final precioLimpio = precio.text
        .trim()
        .replaceAll('.', '')
        .replaceAll(',', '');

    final precioNumerico =
        double.tryParse(precioLimpio);

    if (nombre.text.trim().isEmpty ||
        precioNumerico == null ||
        precioNumerico < 0) {
      mostrarMensaje(
        context,
        'Completa el nombre y un precio válido.',
      );
      return;
    }

    final codigoNuevo = codigo.text.trim();

    if (codigoNuevo.isNotEmpty &&
        widget.codigosOcupados.contains(codigoNuevo)) {
      mostrarMensaje(
        context,
        'Este código de barras ya está registrado.',
      );
      return;
    }

    final producto = Producto(
      id: widget.original?.id ?? '',
      nombre: nombre.text.trim(),
      categoria: categoria,
      codigo: codigoNuevo,
      marca: marca.text.trim(),
      variedad: variedad.text.trim(),
      contenido: contenido.text.trim(),
      imagenUrl: imagen.text.trim(),
      precio: precioNumerico,
    );

    Navigator.pop(context, producto);
  }

  @override
  Widget build(BuildContext context) {
    final titulo = widget.original != null
        ? 'Editar producto'
        : widget.precargado != null
            ? 'Revisar producto'
            : 'Agregar producto';

    return Scaffold(
      appBar: AppBar(title: Text(titulo)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (imagen.text.isNotEmpty)
            Image.network(
              imagen.text,
              height: 145,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) {
                return const Icon(
                  Icons.inventory_2_outlined,
                  size: 95,
                  color: azul,
                );
              },
            )
          else
            const Icon(
              Icons.inventory_2_outlined,
              size: 95,
              color: azul,
            ),
          const SizedBox(height: 15),
          if (widget.precargado != null) ...[
            const Text(
              'Revisa los datos obtenidos del código de barras. '
              'El producto se guardará cuando presiones Guardar.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 15),
          ],
          campo(
            nombre,
            'Nombre del producto *',
          ),
          campo(variedad, 'Variedad'),
          campo(marca, 'Marca'),
          campo(
            contenido,
            'Contenido / Presentación',
          ),
          DropdownButtonFormField<String>(
            initialValue: categoria,
            decoration: const InputDecoration(
              labelText: 'Categoría',
            ),
            items: categorias.map((item) {
              return DropdownMenuItem(
                value: item,
                child: Text(item),
              );
            }).toList(),
            onChanged: (valor) {
              if (valor != null) {
                setState(() => categoria = valor);
              }
            },
          ),
          const SizedBox(height: 14),
          campo(codigo, 'Código de barras'),
          campo(
            precio,
            'Precio (CLP) *',
            numero: true,
          ),
          campo(
            imagen,
            'URL de fotografía (opcional)',
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.pop(context);
                  },
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: guardar,
                  icon: const Icon(
                    Icons.save_outlined,
                  ),
                  label: const Text('Guardar'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ==================================================
// ESCÁNER DE CÓDIGOS DE BARRAS
// ==================================================

class PantallaCamara extends StatefulWidget {
  const PantallaCamara({super.key});

  @override
  State<PantallaCamara> createState() =>
      _PantallaCamaraState();
}

class _PantallaCamaraState
    extends State<PantallaCamara> {
  final MobileScannerController controlador =
      MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  bool detectado = false;

  @override
  void dispose() {
    controlador.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Escanear código'),
        actions: [
          IconButton(
            onPressed: controlador.toggleTorch,
            icon: const Icon(
              Icons.flash_on_outlined,
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: controlador,
            onDetect: (captura) {
              if (detectado || !mounted) return;

              for (final codigo in captura.barcodes) {
                final valor = codigo.rawValue;

                if (valor != null &&
                    valor.trim().isNotEmpty) {
                  detectado = true;

                  Navigator.pop(
                    context,
                    valor.trim(),
                  );

                  break;
                }
              }
            },
          ),
          const Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.all(28),
              child: Text(
                'Apunta la cámara al código de barras del producto',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==================================================
// ADMINISTRACIÓN
// ==================================================

class PanelAdministracion extends StatelessWidget {
  const PanelAdministracion({super.key});

  @override
  Widget build(BuildContext context) {
    final usuario =
        FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Administración'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Center(
            child: Icon(
              Icons.admin_panel_settings_outlined,
              color: azul,
              size: 75,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Panel de administradora',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 20),
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.verified_user_outlined,
                color: azul,
              ),
              title: const Text(
                'Cuenta administradora',
              ),
              subtitle: Text(
                usuario?.email ?? 'Sin correo',
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.key_outlined,
              ),
              title: const Text(
                'Código de invitación',
              ),
              subtitle: const Text(
                'Pendiente de configurar de forma segura',
              ),
              onTap: () {
                mostrarMensaje(
                  context,
                  'Primero configuraremos los permisos '
                  'de registro de trabajadores.',
                );
              },
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(
                Icons.people_outline,
              ),
              title: const Text(
                'Trabajadores registrados',
              ),
              subtitle: const Text(
                'Disponible al activar el registro',
              ),
              onTap: () {
                mostrarMensaje(
                  context,
                  'El registro de trabajadores '
                  'todavía no está habilitado.',
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
