import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:intl/intl.dart';

// ---------------- Models ----------------

class LocationSuggestion {
  final String name;
  final String country;
  final double latitude;
  final double longitude;

  LocationSuggestion({
    required this.name,
    required this.country,
    required this.latitude,
    required this.longitude,
  });

  @override
  String toString() => '$name, $country';
}

class Debouncer {
  final int milliseconds;
  Timer? _timer;

  Debouncer({required this.milliseconds});

  run(VoidCallback action) {
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: milliseconds), action);
  }
}

class WeatherData {
  final double temperature;
  final double windSpeed;
  final double precipitation;
  final int humidity;

  WeatherData({
    required this.temperature,
    required this.windSpeed,
    required this.precipitation,
    required this.humidity,
  });

  factory WeatherData.fromJson(Map<String, dynamic> json) {
    final daily = json['daily'];
    return WeatherData(
      temperature: (daily['temperature_2m_max'][0] as num).toDouble(),
      windSpeed: (daily['windspeed_10m_max'][0] as num).toDouble(),
      precipitation: (daily['precipitation_sum'][0] as num).toDouble(),
      humidity: 65, // Using a fixed value as the API doesn't provide it daily
    );
  }
}

class WeatherProbabilities {
  final int veryHot;
  final int veryCold;
  final int veryWindy;
  final int veryWet;
  final int veryUncomfortable;

  WeatherProbabilities({
    required this.veryHot,
    required this.veryCold,
    required this.veryWindy,
    required this.veryWet,
    required this.veryUncomfortable,
  });
}

// ---------------- App Start ----------------

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Weather App',
      theme: ThemeData(
        brightness: Brightness.dark,
        primarySwatch: Colors.blue,
        scaffoldBackgroundColor: const Color(0xFF121212),
        cardColor: const Color(0xFF1E1E1E),
      ),
      home: const WeatherHomePage(),
    );
  }
}

// ---------------- Main Screen ----------------

class WeatherHomePage extends StatefulWidget {
  const WeatherHomePage({super.key});
  @override
  State<WeatherHomePage> createState() => _WeatherHomePageState();
}

class _WeatherHomePageState extends State<WeatherHomePage> {
  bool _isLoading = false;
  String? _error;
  WeatherData? _weatherData;
  WeatherProbabilities? _probabilities;
  final TextEditingController _locationController = TextEditingController();
  DateTime _selectedDate = DateTime.now();
  final _debouncer = Debouncer(milliseconds: 500);
  String _displayLocation = "";

  // ---------------- Fetch weather data ----------------
  Future<void> _fetchWeatherData(String location, DateTime date,
      {double? lat, double? lon}) async {
    setState(() {
      _isLoading = true;
      _error = null;
      _weatherData = null;
      _probabilities = null;
      _displayLocation = location;
    });

    try {
      double latitude;
      double longitude;

      if (lat == null || lon == null) {
        // Try Open-Meteo geocoding first
        final geoUri = Uri.parse(
            'https://geocoding-api.open-meteo.com/v1/search?name=${Uri.encodeComponent(location)}&count=10&language=en&format=json');
        final geoResponse = await http.get(geoUri);

        Map<String, dynamic>? coords;
        if (geoResponse.statusCode == 200) {
          final geoData = json.decode(geoResponse.body);
          if (geoData['results'] != null && geoData['results'].isNotEmpty) {
            coords = geoData['results'][0];
          }
        }

        // Fallback to Nominatim if Open-Meteo fails
        if (coords == null) {
          final fallback = await _fallbackNominatim(location);
          if (fallback == null) {
            throw Exception('Location not found. Try another name.');
          }
          latitude = fallback.latitude;
          longitude = fallback.longitude;
          setState(() {
            _displayLocation = fallback.name;
          });
        } else {
          latitude = coords['latitude'];
          longitude = coords['longitude'];
          setState(() {
            _displayLocation = "${coords?['name']}, ${coords?['country']}";
          });
        }
      } else {
        latitude = lat;
        longitude = lon;
      }

      final dateStr = DateFormat('yyyy-MM-dd').format(date);
      final weatherUri = Uri.parse(
          'https://api.open-meteo.com/v1/forecast?latitude=$latitude&longitude=$longitude&daily=temperature_2m_max,precipitation_sum,windspeed_10m_max&start_date=$dateStr&end_date=$dateStr&timezone=auto');

      final weatherResponse = await http.get(weatherUri);
      if (weatherResponse.statusCode != 200) {
        throw Exception('Failed to fetch weather data.');
      }

      final weatherData =
      WeatherData.fromJson(json.decode(weatherResponse.body));
      final probabilities = _calculateProbabilities(weatherData);

      setState(() {
        _weatherData = weatherData;
        _probabilities = probabilities;
      });
    } catch (e) {
      print("--- ERROR CAUGHT --- \n$e");
      setState(() {
        _error = e.toString().replaceFirst("Exception: ", "");
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  // ---------------- Location suggestions ----------------
  Future<List<LocationSuggestion>> _fetchLocationSuggestions(
      String query) async {
    if (query.isEmpty) return [];

    final uri = Uri.parse(
        'https://geocoding-api.open-meteo.com/v1/search?name=${Uri.encodeComponent(query)}&count=10&language=en&format=json');

    try {
      final response = await http.get(uri);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['results'] != null) {
          return (data['results'] as List).map((item) {
            return LocationSuggestion(
              name: item['name'],
              country: item['country'] ?? '',
              latitude: item['latitude'],
              longitude: item['longitude'],
            );
          }).toList();
        }
      }
    } catch (e) {
      print("Error fetching suggestions: $e");
    }

    return [];
  }

  // ---------------- Nominatim fallback ----------------
  Future<LocationSuggestion?> _fallbackNominatim(String query) async {
    final uri = Uri.parse(
        "https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(query)}&format=json&limit=1");
    final response =
    await http.get(uri, headers: {"User-Agent": "weather-app"});
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data.isNotEmpty) {
        return LocationSuggestion(
          name: data[0]['display_name'],
          country: '', // Nominatim often includes country in display_name
          latitude: double.parse(data[0]['lat']),
          longitude: double.parse(data[0]['lon']),
        );
      }
    }
    return null;
  }

  // ---------------- Probability calculation ----------------
  WeatherProbabilities _calculateProbabilities(WeatherData weather) {
    int calculate(double value, double min, double scale) =>
        (value - min < 0 ? 0 : (value - min) * scale).clamp(0, 100).round();

    final uncomfortableValue =
        (weather.humidity - 60) * 2 + (weather.temperature - 22).abs() * 1.5;

    return WeatherProbabilities(
      veryHot: calculate(weather.temperature, 30, 3),
      veryCold: calculate(10 - weather.temperature, 0, 3),
      veryWindy: calculate(weather.windSpeed, 20, 2),
      veryWet: calculate(weather.precipitation, 0, 10),
      veryUncomfortable: uncomfortableValue.clamp(0, 100).round(),
    );
  }

  void _onSearch() {
    if (_locationController.text.isNotEmpty) {
      FocusScope.of(context).unfocus();
      _fetchWeatherData(_locationController.text, _selectedDate);
    }
  }

  Future<void> _selectDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate:
      DateTime.now().subtract(const Duration(days: 365)), // Can look at past year
      lastDate: DateTime.now().add(const Duration(days: 14)), // Forecast limit
    );
    if (picked != null && picked != _selectedDate) {
      setState(() => _selectedDate = picked);
    }
  }

  @override
  void dispose() {
    _locationController.dispose();
    _debouncer._timer?.cancel();
    super.dispose();
  }

  // ---------------- UI ----------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            _buildHeroSection(),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                children: [
                  _buildLocationSearch(),
                  const SizedBox(height: 24),
                  if (_isLoading)
                    const Center(child: CircularProgressIndicator()),
                  if (_error != null)
                    Container(
                      padding: const EdgeInsets.all(16.0),
                      decoration: BoxDecoration(
                        color: Colors.red.withOpacity(0.1),
                        border: Border.all(color: Colors.red.withOpacity(0.3)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Error: $_error',
                        style: const TextStyle(color: Colors.red),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  if (_probabilities != null && _weatherData != null)
                    _buildResultsSection(key: ValueKey(_displayLocation)),
                ],
              ),
            ),
            const SizedBox(height: 50),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroSection() {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          height: 300,
          decoration: const BoxDecoration(
              image: DecorationImage(
                  image: NetworkImage(
                      'https://images.unsplash.com/photo-1592210454359-9043f067919b?q=80&w=2070'),
                  fit: BoxFit.cover)),
        ),
        Container(
          height: 300,
          decoration: BoxDecoration(
              gradient: LinearGradient(
                  colors: [
                    Colors.black.withOpacity(0.4),
                    Colors.black.withOpacity(0.8)
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Column(
            children: [
              const Text(
                'Will It Rain On My Parade?',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 42,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    shadows: [Shadow(blurRadius: 10.0, color: Colors.black)]),
              ),
              const SizedBox(height: 8),
              Text(
                'Plan your outdoor adventures with confidence.',
                textAlign: TextAlign.center,
                style:
                TextStyle(fontSize: 16, color: Colors.white.withOpacity(0.9)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLocationSearch() {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Autocomplete<LocationSuggestion>(
              fieldViewBuilder:
                  (context, textEditingController, focusNode, onFieldSubmitted) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (_locationController.text != textEditingController.text) {
                    _locationController.text = textEditingController.text;
                  }
                });

                return TextFormField(
                  controller: textEditingController,
                  focusNode: focusNode,
                  decoration: const InputDecoration(
                      labelText: 'Enter Location',
                      border: OutlineInputBorder(),
                      suffixIcon: Icon(LucideIcons.mapPin)),
                  onFieldSubmitted: (_) => _onSearch(),
                );
              },
              optionsBuilder: (TextEditingValue textEditingValue) async {
                if (textEditingValue.text == '') {
                  return const Iterable<LocationSuggestion>.empty();
                }
                Completer<List<LocationSuggestion>> completer = Completer();
                _debouncer.run(() async {
                  final suggestions =
                  await _fetchLocationSuggestions(textEditingValue.text);
                  if (mounted) completer.complete(suggestions);
                });
                return await completer.future;
              },
              optionsViewBuilder: (context, onSelected, options) {
                return Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    elevation: 4.0,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 200),
                      child: ListView.builder(
                        padding: EdgeInsets.zero,
                        itemCount: options.length,
                        shrinkWrap: true,
                        itemBuilder: (BuildContext context, int index) {
                          final LocationSuggestion option =
                          options.elementAt(index);
                          return ListTile(
                              title: Text(option.name),
                              subtitle: Text(option.country),
                              onTap: () => onSelected(option));
                        },
                      ),
                    ),
                  ),
                );
              },
              displayStringForOption: (LocationSuggestion option) => option.name,
              onSelected: (LocationSuggestion selection) {
                FocusScope.of(context).unfocus();
                _locationController.text = selection.name;
                _fetchWeatherData(selection.name, _selectedDate,
                    lat: selection.latitude, lon: selection.longitude);
              },
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Icon(LucideIcons.calendar, size: 20),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(
                        "Date: ${DateFormat.yMMMd().format(_selectedDate)}",
                        style: const TextStyle(fontSize: 16))),
                TextButton(
                    onPressed: () => _selectDate(context),
                    child: const Text('Change')),
              ],
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _onSearch,
              style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8))),
              child: const Text('Search'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultsSection({Key? key}) {
    final List<Widget> weatherCards = [
      WeatherCard(
          title: "Very Hot",
          icon: LucideIcons.thermometer,
          probability: _probabilities!.veryHot,
          color1: Colors.orange,
          color2: Colors.red),
      WeatherCard(
          title: "Very Cold",
          icon: LucideIcons.snowflake,
          probability: _probabilities!.veryCold,
          color1: Colors.lightBlue,
          color2: Colors.blue),
      WeatherCard(
          title: "Very Windy",
          icon: LucideIcons.wind,
          probability: _probabilities!.veryWindy,
          color1: Colors.cyan,
          color2: Colors.teal),
      WeatherCard(
          title: "Very Wet",
          icon: LucideIcons.cloudRain,
          probability: _probabilities!.veryWet,
          color1: Colors.blueAccent,
          color2: Colors.indigo),
      WeatherCard(
          title: "Uncomfortable",
          icon: LucideIcons.frown,
          probability: _probabilities!.veryUncomfortable,
          color1: Colors.purple,
          color2: Colors.pink),
    ];

    return Column(
      key: key,
      children: [
        const Text("Weather Condition Forecast",
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Text("Based on conditions for $_displayLocation",
            style: TextStyle(color: Colors.white.withOpacity(0.7))),
        const SizedBox(height: 24),
        GridView.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 200,
              childAspectRatio: 1.0,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16),
          itemCount: weatherCards.length,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemBuilder: (context, index) => weatherCards[index],
        ),
        const SizedBox(height: 24),
        _buildRawDataDisplay(),
      ],
    );
  }

  Widget _buildRawDataDisplay() {
    final List<Widget> dataPoints = [
      _dataPoint("Temperature", "${_weatherData!.temperature}°C"),
      _dataPoint("Wind", "${_weatherData!.windSpeed} km/h"),
      _dataPoint("Rain", "${_weatherData!.precipitation} mm"),
      _dataPoint("Humidity", "${_weatherData!.humidity}% (est.)"),
    ];

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text("Raw Weather Data",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 2.2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: dataPoints.length,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemBuilder: (context, index) => dataPoints[index],
          )
        ]),
      ),
    );
  }

  Widget _dataPoint(String label, String value) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          label,
          style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 12),
        ),
        const SizedBox(height: 4),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}

// ---------------- Completed and Corrected WeatherCard Widget ----------------

class WeatherCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final int probability;
  final Color color1;
  final Color color2;

  const WeatherCard(
      {super.key,
        required this.title,
        required this.icon,
        required this.probability,
        required this.color1,
        required this.color2});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color1, color2],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Icon(icon, size: 30, color: Colors.white),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
              textAlign: TextAlign.center,
            ),
            Text(
              '$probability%',
              style: TextStyle(
                color: Colors.white.withOpacity(0.9),
                fontSize: 26,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}