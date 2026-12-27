import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// 2048 short English words, so each one drawn from them is worth 11 bits.
///
/// Written for AuthPass. Words which sound like another one of the list are
/// left out. Passwords are stored nowhere as positions of this list, so it can
/// be changed.
final List<String> passphraseWords = List.unmodifiable(
  _words.split(RegExp(r'\s+')),
);

@NonNls
const _words = '''
acorn acre aerial afloat agent agile aim air airport aisle alarm album
alder alert alley aloe alone alpaca alpine amaze amber ample anchor angle
animal ankle annual answer antler anvil apple april apron aqua arcade arch
archway arctic area arena arm armchair armor army arrow art artist ash
asleep aspen asset atlas atom atrium attic audio august aunt author autumn
aviator avocado awake award awning axis baby back bacon badge badger bag
bagel bagpipe bake baker bakery balance balcony ball ballad ballet balloon
ballot balm bamboo banana band banjo bank banner bar barbecue bark barley
barn barrel baseball basic basil basin basket bath bathtub baton battery
bay bazaar beach beacon bead beak beam bean beanbag bear beard beaver bed
bee beech beef beehive beetle beige bell belt bench bend beret berry best
better bicycle big bike bingo birch bird biscuit bison bite black blade
blank blanket blaze blend blender blink blizzard block blond bloom blossom
blouse blue bluff blur board boast boat body boil bold bolt bonbon bone
bonfire bonnet bonus book boost boot border borrow boss bottle bottom
boulder bounce bouquet bow bowl box brace bracket braid brain brake branch
brass brave bread break breeze brew brick bridge brief bright brisk broad
broccoli bronze brook broom brother brown brownie brush bubble bucket
buckle bud budget buffalo buggy bulb bulk bulldog bumper bundle bungalow
bunny buoy burger burrow bush butter button cabbage cabin cabinet cable
cactus cafe cage cake calendar calf call calm camel camera camp camper
campfire canal candle candy cane canoe canvas canyon cape captain car
caramel caravan card cardigan cargo carnival carol carousel carp carpet
carrot cart carton carve case cash cashew cashmere casino castle casual
cat catalog catch cattle cave cedar ceiling celery cellar cello cement
census center ceramic cereal chain chair chalk champion chance channel
chapel chapter chariot charm chart chase cheek cheer cheese cheetah chef
cherry chess chest chestnut chew chicken chief chili chimney chin chip
chipmunk choice choir chorus cider cinder cinema cinnamon circle circus
citadel citizen citrus city clam clap clarinet class classic claw clay
clean clear clerk clever click cliff climate climb clinic clip cloak clock
cloth cloud clover clown club clue coach coal coast coat cobalt cobbler
cobra cockatoo cocoa coconut cod code coffee coil coin cold collar college
collie color colt column comb comedy comet comfort comic common compass
concert condor cone confetti cook cookie cool copper copy coral cord cork
corn corner cosmic costume cottage cotton couch count country couple
courage course court cousin cover cow coyote cozy crab cradle craft crane
crater crayfish crayon cream create creature credit creek crew cricket
crisp crocus crop croquet cross crowd crown cruise crumb crust crystal cub
cube cuckoo cucumber cup cupboard cupcake curious curl currant curry
curtain curve cushion custom cycle cymbal daffodil daily dairy daisy dance
dancer daring dark dart dash date daughter dawn day deal deck deer degree
delta denim dentist depot depth derby desert design desk dessert detour
device dial diamond diary dice diet dig digit dime diner dinghy dingo
dinner dip disco dish disk dive dizzy dock doctor dog doll dollar dolphin
domain dome domino donkey donut door doorbell doorway dot double dough
dove down dozen draft dragon drama draw drawer dream dress drift drill
drink drive driveway drop drum dry duck duet dugout dumpling dune dusk
dust duty dwarf eager eagle early earring earth easel east easy echo
eclair eclipse edge effort egg eggplant eight elastic elbow elder electric
elegant element elephant elf elk elm ember emerald employ emu enamel
encore energy enjoy enough entry envelope epic erase ermine escape event
exam example exotic eye fable fabric factor factory fairy faith falafel
falcon family fan fancy fanfare farm farmer fashion fast faucet feast
feather february feed fence fennel fern ferry festival fiber fiction
fiddle field fig figure film finch finger finish fire firefly fireman
first fish fishbowl fix flag flagpole flake flame flamingo flannel flash
flask flat flavor flex flight flint flock flood floor flora flounder
flower fluffy flute fly foam focus fog foil fold folk fondue font food
foot footpath forest forget fork fort fortune forum fossil fountain fox
foxglove frame freckle free freeze fresh friday fridge friend fringe
frisbee frog front frost frozen fruit fudge funny fur gadget galaxy
galleon gallery gallop game garage garden garland garlic gate gazebo
gazelle gear gecko gem gentle geranium geyser gherkin giant gift ginger
giraffe glacier glass glide glider glitter globe glove glow glue goal goat
goblet gold goldfish golf gondola goose gopher gorilla gourd grace grain
grand granola grant grape graph grass gravel gravity gravy gray great
green greet grid grill grin grip grocery grotto ground group grove grow
guard guess guest guide guitar gull gum guppy gym hair hall halo hammer
hammock hamster hand handle handy harbor harp hat hatch haven hawk
haystack hazel head headband health heart heat heavy hedge hedgehog height
hello helmet hen herb herd hero heron herring hidden highway hike hiker
hill hint hip hippo history hobby hockey holiday hollow home honest honey
honeybee hood hoof hook hoop hop hope horizon horn hornet horse hose
hospital host hotel hound hour house hover hub hull human humor hundred
hungry hunt hurry husky hut hybrid hydrant hymn ice iceberg icicle icing
icon idea igloo iguana image imagine improve impulse inch indigo indoor
infant info ink inlet inn insect inside install instant invent invite iris
iron island ivory ivy jackal jacket jackpot jade jaguar jam january jar
jasmine jaw jazz jeans jelly jersey jet jetty jewel jigsaw jingle job
jockey jog joke jolly journal journey joy judge juggle juice july jumbo
jump junction june jungle junior juniper jury kale kangaroo karate kayak
kebab kelp kennel kernel kettle key keyboard kick kid kilt kimono kind
king kingdom kiosk kitchen kite kitten kiwi knapsack knee knit knob knock
koala label lace ladder ladle lady ladybug lagoon lake lamb lamp lamppost
lance land lane language lantern laptop large lark laser latte laugh
launch laundry lava lavender lawn lawyer layer lazy lead leader leaf
league leash leather lecture ledge leek legend lemon lemonade lentil
leopard lesson letter lettuce lever library lid lift light lilac lily lime
limerick linen lion lip liquid list listen lizard llama loaf lobby lobster
local lock locket lodge loft log logic lollipop loop lotion lotus loud
lounge love loyal lucky luggage lumber lunar lunch lung lute luxury lynx
lyric macaroni machine mackerel magenta magic magnet magnolia magpie
mahogany mail major mallet mammoth manage mandolin mango manner mantle
manual map maple marathon marble march margin marigold marina mark market
marmot maroon marsh mask master mat math mattress maximum mayor maze
meadow meal media medium meerkat mellow melody melon memo memory menu meow
mermaid merry mesh message metal meteor meter midnight mild mile milk mill
million mimic mineral mini minnow mint mirror mission mist mitten mix
mixer mobile moccasin modest module monday monitor monkey monocle month
mood moon moonbeam moose morning mosaic moss motel mother motor mountain
mouse mouth movie mud muffin mug mulberry mule mural muscle museum
mushroom music mussel mustard myself mystery nail name nap napkin narrow
narwhal nation native nature navy neat neck nectar needle neighbor neon
nephew nest net news newt nice nickel niece night nimble noble noise nomad
noodle north nose note nougat novel november number nurse nut nutmeg
nutshell nylon oak oar oasis oat oatmeal object oboe observe ocean october
octopus offer office oil olive omelet onion onyx opal opera opinion option
orange orbit orchard orchid order oregano organ origin osprey ostrich
otter outdoor outfit outside oval oven owl owner oxygen oyster pace pack
package paddle paddock padlock page pagoda paint palace palette palm pan
pancake panda panel panther pants papaya paper paprika papyrus parade
parasol parcel parent park parka parrot parsley parsnip partner party
passport pasta paste pastel pastry patch path patio patrol pattern
pavilion paw pea peace peach peacock peak peanut pear pearl pebble pecan
pedal pelican pen pencil penguin penny pepper perfume person pet petal
petunia phone photo phrase piano pick pickle picnic picture pie pier
pigeon pilgrim pillar pillow pilot pinch pine pink pinwheel pioneer pipe
piston pitch pizza place plaid plan plane planet plank plant plate plateau
platform platypus play player plaza plenty plot plow plug plum plume plus
pocket poem poet polar pole police polish polka pollen pond pony pool
popcorn poplar poppy popular porch port portrait position post postcard
poster pot potato pottery pouch powder power practice prairie praise
premium press pretzel price pride primary print prism private prize
program proud prune pudding puddle puffin pull pulp pulse puma pump
pumpkin punch pupil puppet puppy purple purse puzzle pyramid quail quarter
quartz queen quest question quick quiet quill quilt quiver quiz quote
rabbit raccoon race racket radar radio radish raft rail rain rainbow
raisin rake rally ramp ranch random range rapid rattle raven ravine razor
read rebel recipe record recycle red reef reflect refresh relax relay
remedy remember remind repair repeat reply rescue reunion reveal review
reward rhubarb rhyme rhythm ribbon rice rich riddle ride ridge ring rinse
ripple river road roast robe robin robot rock rocket rodeo roll roof
rookie room rooster root rope rose rosemary rotate route rover row royal
rubber ruby rucksack rudder rug rugby ruler rumba runner runway rural
rustic saddle safari saffron sage sail sailboat sailor salad salmon salon
salsa salt salute sample sand sandal sandbox sandwich sapphire sardine
satin saturday sauce saucer sauna savanna save savory scale scallop scan
scarf scenic school science scissors scone scoop scooter score scout
screen screw script scroll scuba sculpt seagull seahorse seal search
seashell season seat seaweed senior sequel sesame shade shadow shake
shallow shape shark shed sheep sheet shelf shell shelter sheriff shield
shift shine ship shirt shoe shoelace shop shore shorts shoulder shovel
shower shrimp shrub shuffle shuttle shy sidewalk sight sign signal silent
silk silver sing singer single siren sister skate sketch ski skill skin
skip skirt sky skylight slate sled sleep sleeve slice slide slim slipper
slope slot smart smile smoke smooth snack snail snow snowball snowman soap
soccer social sock soda sofa soft solar soldier solid solo solve sombrero
sonar song sorbet sound soup south space spaniel spark sparrow speech
speed spice spider spin spinach spiral spirit splash split sponge spoon
sport spot spray spread spring sprout spruce square squash squid squirrel
stable stadium staff stage stair stallion stamp staple star stardust
starfish station statue steam steel steep stem stereo stew stick stilt
stir stitch stock stone stool store stork storm story stove straw stream
street stretch string stripe strong studio study style sublime subway
sugar suit suitcase summer summit sun sunday sundial sunny sunrise sunset
super supper supply surf surface surprise sushi swamp swan sweater sweet
swift swim swing switch sword symbol symphony syrup system tablet taco
tadpole tag tail tailor talent tandem tango tank tape tart task taste
tavern taxi tea teach teacher teacup teal team teapot teaspoon temple
tempo ten tender tennis tent terrace terrier test thaw theater theme
theory thermal thicket thimble thistle thread thrive throne thumb thunder
thursday ticket tide tidy tie tiger tight tile timber tin tip tire tissue
toad toast today toffee token tomato tomorrow tone tongue tonight tool
toolbox tooth top topaz topic torch tortoise toucan tour towel tower town
toy track tractor traffic trail train transit travel tray treasure treat
tree treetop trek trellis trend triangle tribe trick trim trio trip triple
trombone trophy tropical trot trout truck trumpet trunk tuba tube tuesday
tugboat tulip tuna tundra tunnel turbine turbo turkey turnip turtle tutor
tuxedo twice twig twin twist ukulele umbrella uncle unicorn uniform union
unity universe unlock unusual upbeat upgrade urban urchin vacant vacation
valley valve van vanilla vapor variety vase vast vault vector veil velvet
vendor verb verse version vessel veteran villa village vine vinegar
vineyard vintage violet violin visa visual vital vivid vocal voice volcano
volley volume voyage waffle wagon waist walk walkway wall wallet walnut
walrus waltz wander warbler warm wash wasp watch water waterway wave
wealth weather weave web wedding weekend welcome wetland whale wheat wheel
whisker whisper whistle white widget width wiggle wild willow wind
windmill window windsock wing winner winter wire wishbone witty wizard
wolf wombat wonder wood wool word workshop world wreath wren wrench wrist
yacht yard yarn year yeast yellow yodel yoga yogurt yoyo yummy zebra
zeppelin zest zigzag zinc zipper zodiac zone zoo zoom zucchini''';
