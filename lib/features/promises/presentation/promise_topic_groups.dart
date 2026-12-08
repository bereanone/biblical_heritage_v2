/// Browsing headings only: original category strings remain the storage keys.
const _topicFamilies = <String, List<String>>{
  'Knowing God': [
    'A Living God',
    'A Loving God',
    'A True God',
    'A Willing God',
    'A Wise God',
    'An Almighty God',
    'Holy Spirit',
  ],
  'Comfort and Hope': [
    'A Song in the Night',
    'Hope',
    'Inferiority',
    'Needs--All',
    'Need—Every',
    'Students, etc. Forsaken',
    "Students, etc. Presence—God's",
    'Students, etc. Problems',
    'Students, etc. Sudden Trouble',
    'Students, etc. Sing—to',
  ],
  'Faith and Salvation': [
    'Added Conditions',
    'Cherished Sin',
    'Cleansing',
    'Faith',
    'For Me?',
    'Forgiveness',
    'Guilt',
    'Harmonizing',
    'Hatred for Sin',
    'In Christ',
    'New Heart',
    'Obedience',
    'Persistence',
    'Rationalization',
    'Repentance',
    'Salvation',
    'Victory',
    'Wisdom, Guidance',
    'Students, etc, Faith',
    'Students, etc, Spirit–Holy',
    'Students, etc. Backsliding',
    'Students, etc. Christlikeness',
    'Students, etc. Deliverance',
    'Students, etc. Faithful',
    'Students, etc. Forgiveness',
    'Students, etc. Guidance',
    'Students, etc. Life-Eternal',
    'Students, etc. Life-New',
    'Students, etc. Nature-New',
    'Students, etc. Obedient',
    'Students, etc. Rebellion',
    'Students, etc. Righteousness Imparted',
    'Students, etc. Righteousness Imputed',
    'Students, etc. Salvation',
    'Students, etc. Wisdom',
    'Students, etc. Wiser',
  ],
  'Relationships and Service': [
    'Fellowship',
    'For Salvation of Children',
    'Humility',
    'Love',
    'Souls',
    'Uncritical',
    'Unselfish',
    'Students, etc. Associates',
    'Students, etc. Bitterness',
    'Students, etc. Bossiness',
    'Students, etc. Honor Parents',
    'Students, etc. Incompatibility',
    'Students, etc. Infatuation',
    'Students, etc. Judging',
    'Students, etc. Make Friends',
    'Students, etc. Mate',
    'Students, etc. Retaliation',
    'Students, etc. Ridicule',
    'Students, etc. Show-off',
    'Students, etc. Slander',
    'Students, etc. Soul-winning',
    'Students, etc. Speak–To',
    'Students, etc. Temper',
    'Students, etc. Witnessing',
  ],
  'Work and Learning': [
    'Diligence',
    'Students, etc, Business',
    'Students, etc. Cheating',
    'Students, etc. Excel',
    'Students, etc. Honor Teachers',
    'Students, etc. Orderliness',
    'Students, etc. Skills--Learn',
    'Students, etc. Stealing',
    'Students, etc. Temporal',
    'Students, etc. Tithing',
    'Students, etc. To Learn',
  ],
  'Health and Habits': [
    'Students, etc. Appetite',
    'Students, etc. Bad Habits',
    'Students, etc. Exaggeration',
    'Students, etc. Fleshly Lusts',
    'Students, etc. Fornication',
    'Students, etc. Health',
    'Students, etc. Lusts-Leading to',
    'Students, etc. Purity',
    'Students, etc. Sex Eyes',
    'Students, etc. Slang',
    'Students, etc. Sleep',
    'Students, etc. Thoughts',
    'Students, etc. Very Bad Habit',
  ],
};

String promiseTopicFamily(String topic) {
  if (topic.startsWith('Fear') ||
      topic == 'Air Travel' ||
      topic == 'Students, etc, Fear' ||
      topic == 'Students, etc. Cast Out Satan') {
    return 'Fear and Protection';
  }
  if (topic.startsWith("Lord's Day")) return 'The Lord’s Day';
  for (final group in _topicFamilies.entries) {
    if (group.value.contains(topic)) return group.key;
  }
  return 'My Categories';
}

String shortPromiseTopic(String topic) => topic
    .replaceFirst(RegExp(r'^Students, etc[.,] '), '')
    .replaceFirst(RegExp(r"^Lord's Day "), '');

Map<String, List<String>> groupPromiseTopics(Iterable<String> topics) {
  final groups = <String, List<String>>{};
  for (final topic in topics.toSet().toList()..sort()) {
    groups.putIfAbsent(promiseTopicFamily(topic), () => []).add(topic);
  }
  const order = [
    'Knowing God',
    'Comfort and Hope',
    'Fear and Protection',
    'Faith and Salvation',
    'Relationships and Service',
    'Work and Learning',
    'Health and Habits',
    'The Lord’s Day',
    'My Categories',
  ];
  return {
    for (final family in order)
      if (groups.containsKey(family)) family: groups[family]!,
  };
}
