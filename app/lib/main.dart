import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

// Dirección del servidor Java. En el navegador del mismo PC vale localhost.
// En el emulador Android el PC se ve como 10.0.2.2: ws://10.0.2.2:8080
// La dirección se elige AL COMPILAR con --dart-define=SERVIDOR=...
// (por ejemplo wss://udit-chat-demo.onrender.com). Sin ese parámetro se usa
// el servidor local: el mismo código sirve para local y para la nube.
const String servidor = String.fromEnvironment(
  'SERVIDOR',
  defaultValue: 'ws://localhost:8080',
);

// La misma conversación que usa la página prueba-websocket.html.
const String conversacion = 'con-general';

void main() {
  runApp(const UditChatApp());
}

/// La app: solo configura el tema y muestra la primera pantalla.
class UditChatApp extends StatelessWidget {
  const UditChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UDIT Chat',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: const PantallaNombre(),
    );
  }
}

// ======================================================================
// PANTALLA 1: el usuario escribe su nombre
// ======================================================================

class PantallaNombre extends StatefulWidget {
  const PantallaNombre({super.key});

  @override
  State<PantallaNombre> createState() => _PantallaNombreState();
}

class _PantallaNombreState extends State<PantallaNombre> {
  final _nombre = TextEditingController();

  void _entrar() {
    final nombre = _nombre.text.trim();
    if (nombre.isEmpty) return; // el servidor rechazaría un usuarioId vacío
    // Pasamos a la pantalla de chat llevándonos el nombre.
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PantallaChat(nombre: nombre)),
    );
  }

  @override
  void dispose() {
    _nombre.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('UDIT Chat')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextField(
              controller: _nombre,
              decoration: const InputDecoration(labelText: 'Tu nombre'),
              onSubmitted: (_) => _entrar(),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _entrar, child: const Text('Entrar')),
          ],
        ),
      ),
    );
  }
}

// ======================================================================
// PANTALLA 2: el chat
// ======================================================================

class PantallaChat extends StatefulWidget {
  final String nombre;

  const PantallaChat({super.key, required this.nombre});

  @override
  State<PantallaChat> createState() => _PantallaChatState();
}

class _PantallaChatState extends State<PantallaChat> {
  late final WebSocketChannel _canal; // la conexión con el servidor
  final _texto = TextEditingController();

  // Lo que se pinta en pantalla. Cada mensaje es el Map que manda el servidor
  // (id, conversacionId, emisorId, texto, enviadoEn).
  final List<Map<String, dynamic>> _mensajes = [];
  String? _error;

  /// Se ejecuta UNA vez, al aparecer la pantalla: abrimos la conexión.
  @override
  void initState() {
    super.initState();
    _canal = WebSocketChannel.connect(Uri.parse(servidor));

    // Primer mensaje del protocolo: UNIRSE a la conversación.
    _canal.sink.add(jsonEncode({
      'evento': 'UNIRSE',
      'conversacionId': conversacion,
      'usuarioId': widget.nombre,
    }));

    // Cada vez que llega algo del servidor, se llama a _recibir.
    _canal.stream.listen(
      _recibir,
      onError: (_) => _mostrarError('Error en la conexión'),
      onDone: () => _mostrarError('Conexión cerrada'),
    );
  }

  void _mostrarError(String texto) {
    // "mounted" es false si la pantalla ya se cerró: entonces no hay nada que pintar.
    if (mounted) setState(() => _error ??= texto);
  }

  /// Es el mismo patrón que SesionCliente.procesar, visto desde el otro lado:
  /// miramos el campo "evento" y decidimos qué hacer.
  void _recibir(dynamic linea) {
    final datos = jsonDecode(linea as String) as Map<String, dynamic>;

    // setState avisa a Flutter de que los datos cambiaron: redibuja la lista.
    setState(() {
      switch (datos['evento']) {
        case 'HISTORIAL':
          // Al entrar, los últimos mensajes guardados en MongoDB.
          _mensajes
            ..clear()
            ..addAll((datos['mensajes'] as List).cast<Map<String, dynamic>>());
        case 'MENSAJE':
          // Un mensaje nuevo de cualquier participante (también los nuestros).
          _mensajes.add(datos['mensaje'] as Map<String, dynamic>);
        case 'ERROR':
          _error = '${datos['codigo']}: ${datos['mensaje']}';
      }
    });
  }

  void _enviar() {
    final texto = _texto.text.trim();
    if (texto.isEmpty) return;
    // Solo mandamos conversación y texto. El emisor, el id y la fecha
    // los pone el SERVIDOR: el cliente no puede falsearlos.
    _canal.sink.add(jsonEncode({
      'evento': 'ENVIAR',
      'conversacionId': conversacion,
      'texto': texto,
    }));
    _texto.clear();
  }

  /// Se ejecuta al salir de la pantalla: cerramos la conexión.
  /// Así el servidor llama a onClose y nos saca de la conversación.
  @override
  void dispose() {
    _canal.sink.close();
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('$conversacion · ${widget.nombre}')),
      body: Column(
        children: [
          if (_error != null)
            Container(
              width: double.infinity,
              color: Colors.red.shade100,
              padding: const EdgeInsets.all(8),
              child: Text(_error!),
            ),
          Expanded(
            child: ListView.builder(
              itemCount: _mensajes.length,
              itemBuilder: (_, i) {
                final m = _mensajes[i];
                final esMio = m['emisorId'] == widget.nombre;
                return ListTile(
                  title: Text(m['texto'] ?? ''),
                  subtitle: Text(m['emisorId'] ?? ''),
                  // Nuestros mensajes en otro color, para distinguirlos.
                  tileColor: esMio ? Colors.indigo.shade50 : null,
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _texto,
                    decoration:
                        const InputDecoration(hintText: 'Escribe un mensaje'),
                    onSubmitted: (_) => _enviar(),
                  ),
                ),
                IconButton(onPressed: _enviar, icon: const Icon(Icons.send)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
