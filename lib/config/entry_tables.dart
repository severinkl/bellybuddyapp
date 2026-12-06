/// Table name for each entry type (`DiaryEntryType.name`).
const entryTableFor = {
  'meal': 'meal_entries',
  'toilet': 'toilet_entries',
  'gutFeeling': 'gut_feeling_entries',
  'drink': 'drink_entries',
  'note': 'note_entries',
};

/// The tables of the care logs: an entry in one makes a day active. A
/// note is none.
const careEntryTables = [
  'meal_entries',
  'toilet_entries',
  'gut_feeling_entries',
  'drink_entries',
];
