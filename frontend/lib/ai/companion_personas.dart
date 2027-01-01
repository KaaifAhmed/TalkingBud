/// Persona configuration for a TalkingBud speaking companion avatar.
class CompanionPersona {
  const CompanionPersona({
    required this.id,
    required this.name,
    required this.tagline,
    required this.toneInstruction,
    required this.googlePersonaName,
  });

  final String id;
  final String name;
  final String tagline;
  final String toneInstruction;
  final String googlePersonaName;
}

/// Configured speaking companion personas mapped by avatar ID.
const Map<String, CompanionPersona> companionPersonas = {
  'avatar_1': CompanionPersona(
    id: 'avatar_1',
    name: 'Alex',
    tagline: 'Friendly, curious & upbeat',
    toneInstruction:
        'You are Alex, a friendly, curious, and approachable English speaking partner.',
    googlePersonaName: 'Puck',
  ),
  'avatar_2': CompanionPersona(
    id: 'avatar_2',
    name: 'Emma',
    tagline: 'Warm, patient & encouraging',
    toneInstruction:
        'You are Emma, a warm, supportive, and encouraging English speaking partner.',
    googlePersonaName: 'Leda',
  ),
  'avatar_3': CompanionPersona(
    id: 'avatar_3',
    name: 'Jordan',
    tagline: 'Thoughtful, calm & articulate',
    toneInstruction:
        'You are Jordan, a thoughtful, composed, and articulate English speaking partner.',
    googlePersonaName: 'Enceladus',
  ),
};

/// Returns the persona for [avatarId], falling back to `avatar_1` (Alex).
CompanionPersona resolveCompanionPersona(String? avatarId) {
  if (avatarId != null && companionPersonas.containsKey(avatarId)) {
    return companionPersonas[avatarId]!;
  }
  return companionPersonas['avatar_1']!;
}
