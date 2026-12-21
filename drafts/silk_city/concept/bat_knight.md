# The Bat of the Walls (CLAUDE-DRAFT)

Everything here is tagged `"draft": "CLAUDE-DRAFT"` for the owner to rewrite. The name is a slot for the project's name generator (`CampaignGen.markov_name`) to fill: **[NAME]**.

## Concept
- A changeling who lives two lives in two bodies.
- **Day form:** a slight, quick, easily overlooked wall-wright. They know every stone, drain and postern in the city's defences, because they repair them.
- **War form:** a towering armoured knight in the city's colours. The bat crest is worked into the armour as the city's own heraldry, not a personal emblem.
- They have studied war, engineering, arms and politics for one reason: to understand the walls well enough to hold them.
- The war form surfaces only in a crisis: the horde at the land gate, pirates in the harbour, a coup in the palace. Between crises it's a rumour, and the city's songs treat it as half myth.
- They answer to no house, which makes every house nervous. That includes Longhhope.

Kept clear of Batman: no pointed-ear cowl, no chest emblem, no gadget belt, no rich-orphan story. The bat here is Valencia's heraldic bat, and the secret identity is a second body, not a mask.

## Mechanics (custom; changelings aren't in the SRD)
**Wall Shape** (bonus action, twice per long rest; lasts until dismissed, until 0 HP in war form, or 1 hour):
- **Wright form** (default): Medium, speed 35 ft, climb 30 ft. Proficient in Athletics, Acrobatics, Stealth and Investigation, plus mason's and smith's tools. Can find a structure's weak point as an action, after which the next attack or siege engine against it deals double damage.
- **War form:** Large, gains temporary HP equal to 2 × level, AC 18 (plate, no Dex), and advantage on Strength checks and saves. Weapon attacks deal an extra 1d8. Allies within 30 ft who can see the knight get +2 to saves against fear.
- **Holding the line:** in war form, enemies within 10 ft count as difficult terrain for creatures leaving it.

The suggested class is fighter (battle master) with an engineering bent. Data-wise: a `unit` with two `forms`. Swapping would reuse the engine's existing wild-shape-style hook, if the ruleset supports it, or need a small `RuleModule`.

## Sample lines (CLAUDE-DRAFT)
- **Wright form, met on the walls:** "Mind the third merlon, it's been loose since the spring. No, I'm not supposed to be up here either."
- **Wright form, asked about the knight:** "The Bat? My nan saw it once, the year the sails came. I think she'd had a few."
- **War form, the horde at the gate:** "Close the inner gate. Everyone else, behind me."
- **War form, to a house head in a coup:** "These walls were raised for the city, not for you."
- **Afterwards, back in the small body, to the party:** "...You didn't see anything. Help me carry these stones."

## Hooks into the city
- The knight is the city's answer to its crest. Rumours of the knight spike in the reputation system whenever the walls are tested.
- **A quest skeleton for the owner:** someone is mapping the knight's appearances to find the changeling. The mapper could be a house, the philosophers, or a pirate captain.
