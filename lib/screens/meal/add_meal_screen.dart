import 'package:flutter/material.dart';

import '../../models/food.dart';
import '../../models/meal.dart';
import '../../services/food_database.dart';

class AddMealScreen extends StatefulWidget {
  const AddMealScreen({super.key});

  @override
  State<AddMealScreen> createState() => _AddMealScreenState();
}

class _AddMealScreenState extends State<AddMealScreen> {
  final TextEditingController foodController = TextEditingController();
  final TextEditingController quantityController = TextEditingController();

  String selectedMeal = "朝食";

  FoodDatabase? foodDb;
  Food? selectedFood;
  List<Food> candidates = [];

  @override
  void initState() {
    super.initState();
    FoodDatabase.load().then((db) {
      if (!mounted) {
        return;
      }
      setState(() {
        foodDb = db;
      });
    });
  }

  @override
  void dispose() {
    foodController.dispose();
    quantityController.dispose();
    super.dispose();
  }

  void _onFoodChanged(String value) {
    setState(() {
      // 入力が変わったら選択済み食品は解除する
      selectedFood = null;
      final db = foodDb;
      if (db == null || value.trim().isEmpty) {
        candidates = [];
      } else {
        candidates = db.search(value.trim()).take(8).toList();
      }
    });
  }

  void _selectFood(Food food) {
    setState(() {
      selectedFood = food;
      foodController.text = food.name;
      candidates = [];
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("食事を追加"),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "食事の種類",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: selectedMeal,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(
                  value: "朝食",
                  child: Text("🍳 朝食"),
                ),
                DropdownMenuItem(
                  value: "昼食",
                  child: Text("🍱 昼食"),
                ),
                DropdownMenuItem(
                  value: "夕食",
                  child: Text("🌙 夕食"),
                ),
                DropdownMenuItem(
                  value: "間食",
                  child: Text("🍪 間食"),
                ),
              ],
              onChanged: (value) {
                if (value == null) {
                  return;
                }

                setState(() {
                  selectedMeal = value;
                });
              },
            ),
            const SizedBox(height: 24),
            const Text(
              "食品名",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: foodController,
              onChanged: _onFoodChanged,
              decoration: const InputDecoration(
                hintText: "例：鶏むね肉",
                border: OutlineInputBorder(),
              ),
            ),
            if (candidates.isNotEmpty)
              Card(
                margin: const EdgeInsets.only(top: 8),
                child: Column(
                  children: candidates
                      .map(
                        (food) => ListTile(
                          dense: true,
                          title: Text(food.name),
                          subtitle: Text(
                            "100gあたり ${food.kcal?.toStringAsFixed(0) ?? '-'} kcal",
                          ),
                          onTap: () => _selectFood(food),
                        ),
                      )
                      .toList(),
                ),
              ),
            if (selectedFood != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  "100gあたり: ${selectedFood!.kcal?.toStringAsFixed(0) ?? '-'} kcal / "
                  "P ${selectedFood!.protein?.toStringAsFixed(1) ?? '-'} g / "
                  "F ${selectedFood!.fat?.toStringAsFixed(1) ?? '-'} g / "
                  "C ${selectedFood!.carbs?.toStringAsFixed(1) ?? '-'} g",
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
            const SizedBox(height: 24),
            const Text(
              "数量",
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: quantityController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                hintText: "例：150",
                suffixText: "g",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () {
                  final food = foodController.text;
                  final quantity = double.tryParse(
                    quantityController.text,
                  );

                  if (food.isEmpty || quantity == null) {
                    return;
                  }

                  // 食品が成分表から選ばれていればその値を使う。
                  // 未選択（自由入力）の場合は栄養素0として登録する。
                  final selected = selectedFood;
                  final meal = Meal(
                    type: selectedMeal,
                    foodName: food,
                    quantity: quantity,
                    foodId: selected?.id,
                    date: DateTime.now(),
                    caloriesPer100g: selected?.kcal ?? 0,
                    proteinPer100g: selected?.protein ?? 0,
                    fatPer100g: selected?.fat ?? 0,
                    carbsPer100g: selected?.carbs ?? 0,
                  );

                  Navigator.pop(
                    context,
                    meal,
                  );
                },
                icon: const Icon(Icons.check),
                label: const Text("保存"),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
