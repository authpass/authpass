import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// 2048 short English words, so each one drawn from them is worth 11 bits.
///
/// Written for AuthPass, without words which sound like another one, which are
/// spelled differently in British and American English, or which are hard to
/// spell. Passwords are stored nowhere as positions of this list, so it can
/// be changed.
final List<String> passphraseWords = List.unmodifiable(
  _words.split(RegExp(r'\s+')),
);

@NonNls
const _words = '''
acorn acre aerial afloat agent agile aim air airbag airport alarm album
alder alert alley aloe alone alpaca alpine amaze amber ample anchor angle
animal ankle annual answer anthill antler anvil applause apple april apron
aqua arcade arch archway arctic area arena arm armchair arrow art artist
ash asleep aspen asset atlas atom atrium attic audio august aunt author
autumn aviator avocado awake award awning axis baby back backpack backyard
bacon badge badger bag bagel bagpipe baker balance balcony ball ballad
ballet balloon ballot balm bamboo banana band banjo bank banner bar
barbecue barefoot bark barley barn barnacle barrel baseball basic basil
basin basket bath bathrobe bathtub baton battery bay bazaar beach beacon
bead beak beam bean beanbag beanie bear beard beaver bed bedroom bee beef
beehive beetle beetroot beige bell belt bench bend beret berry best better
bicycle big bike bingo biplane birch bird birdcage birthday biscuit bison
bite blade blank blanket blaze blender blink blizzard block blond bloom
blossom blouse blue bluebell bluebird bluff blur board boast boat bobcat
bobsled body boil bold bolt bonbon bone bonfire bonnet bonus book bookcase
bookshop boost boot border borrow boss bottle bottom bounce bow bowl box
brace bracket braid brain brake branch brass brave bread breeze brew brick
bridge brief bright brisk broad bronze brook broom brother brownie brush
bubble bucket buckle bud budget buffalo buggy bulb bulk bulldog bullfrog
bumper bundle bungalow bunny buoy burger burrow bush butler butter button
cabbage cabin cabinet cable cactus cafe cage cake calendar calf call calm
camel camera camper campfire canal candle candy cane canoe canvas canyon
cape captain car caramel caravan card cardigan cargo carnival carol
carousel carp carpark carpet carrot cart carton carve case cash cashew
cashmere casino castle casual cat catch catfish cattle cave cedar ceiling
celery cellar cello cement census ceramic chain chair chalk champion
chance channel chapel chapter chariot charm chart chase checkers cheek
cheer cheese cheetah chef cherry chess chest chestnut chew chicken chief
chimney chin chip chipmunk choice choir chorus cider cinder cinema circle
circus citadel citizen citrus city clam clap clarinet class classic claw
clay clean clear clerk clever click cliff climate climb clinic clip cloak
clock cloth cloud clover clown club clue coach coal coast coat cobalt
cobbler cobra cobweb cockpit cocoa coconut code coffee coil coin cold
collar college collie colt column comb comedy comet comfort comic common
compass compost computer concert condor cone confetti cookie cool copper
coral cord cork corn corncob cosmic costume cottage cotton couch count
country couple courage course court cousin cover cow coyote cozy crab
cradle craft crane crater crayfish crayon cream create creature credit
creek crew cricket crisp crocus crop cross crossbow crowd crown cruise
crumb crust crystal cub cuckoo cucumber cup cupboard cupcake curious curl
currant curry curtain curve cushion custom cutlery cycle daily daisy
dancer daring dark dart dash date daughter dawn day deal deck deer degree
delta denim dentist depot depth derby design desk detour device dewdrop
dial diamond diary dice diet dig digit dime dingo dinner dip disco dish
disk dizzy dock doctor dog doll dollar dolphin domain dome domino donkey
door doorbell doorway dot double dough dove down dozen draft dragon drama
draw dream dress drift drill drink drive driveway drop drum dry duck duet
dugout dumbbell dumpling dune dusk dust duty eager eagle early earmuff
earring earth easel east easy echo eclipse edge effort egg eggplant
eggshell eight elastic elbow elder electric elegant element elephant elf
elk elm ember emerald employ emu enamel encore energy enjoy enough entry
envelope epic erase ermine escape event exam example exotic eye eyebrow
fable fabric factory fairy faith falafel falcon family fan fancy fanfare
farmer fashion fast faucet feast feather february feed fence fennel fern
ferry festival fiction fiddle field fig figure film finch finger finish
fire firefly fireman firewood first fish fishbowl fishhook fix flag
flagpole flagship flake flame flamingo flannel flash flask flat flex
flight flint flock flood floor flora flounder flower fluffy flute fly foam
focus fog foil fold folk fondue font food foot footpath forest forget fork
fort fortune forum fossil fountain fox foxglove frame freckle free freeze
fresh friday fridge friend fringe frisbee frog front frost frozen fruit
fudge funny fur gadget galaxy galleon gallery gallop game garage garden
garland garlic gate gazebo gazelle gear gearbox gecko gem gentle geranium
giant gift ginger gingham giraffe glacier glass glider glitter globe glove
glow glue goal goat goblet gold goldfish goldmine golf gondola goose
gopher gorilla gourd grace grain grand granola grant grape graph grass
gravel gravity gravy great green greet grid grill grin grip grocery grotto
ground group grove grow guard guess guest guide guitar gull gum gumdrop
guppy gym hair haircut hall halo hammer hammock hamster hand handbag
handle harp hat hatbox hatch haven haystack hazel head headband headlamp
health heart heat heavy hedge hedgehog height hello helmet hen herb herd
hero heron herring hidden highway hiker hill hilltop hint hip hippo
history hobby hockey holiday hollow home homework honest honey honeybee
hood hoof hook hoop hope horizon horn hornet horse hose hospital host
hotdog hotel hound hour house hover hub hull human hundred hungry hunt
hurry husky hut hybrid hydrant ice iceberg icebox icicle icon idea igloo
iguana image imagine improve impulse inch indigo indoor infant info ink
inkwell inlet inn insect inside install instant invent invite iris iron
island ivory ivy jackal jacket jackpot jade jaguar jam january jar jasmine
jaw jazz jeans jelly jersey jet jetty jewel jigsaw jingle job jockey jog
joke jolly journal journey joy judge juggle juice july jumbo jump junction
june jungle junior juniper jury kale kangaroo karate kayak kebab kelp
kennel kettle key keyboard kick kickball kid kilt kimono kind king kingdom
kiosk kitchen kite kitten kiwi knapsack knee knit knob knock koala label
lace ladder ladle ladybug lagoon lake lakeside lamb lamp lamppost lance
land landmark lane language lantern laptop large lark laser latte laugh
launch laundry lava lavender lawn lawyer layer lazy leader leaf league
leash leather lecture ledge legend lemon lemonade lentil leopard lesson
letter lettuce lever library lid lifeboat lift light lilac lily lime
limerick linen lion lip liquid list listen lizard llama loaf lobby lobster
local lock locket lodge loft log logic lollipop loop lotion lotus loud
lounge love loyal lucky luggage lumber lunar lunch lunchbox lung lute
luxury lynx lyric macaroni machine mackerel magenta magic magnet magnolia
magpie mail mailbox major mallet mammoth manage mandolin mango manner
manual map maple marathon marble march margin marigold marina mark market
marmot maroon marsh mask master mat matchbox math mattress maximum mayor
maze meadow meal media medium meerkat mellow melody melon memo memory menu
meow mermaid merry mesh message metal meteor midday midnight mild mile
milk million mimic mineral mini minnow mint mirror mission mist mitten
mixer mobile modest module molehill monday monitor monkey monocle month
mood moon moonbeam moonrise moose morning mosaic moss motel mother motor
mountain mouse mouth movie mud mudguard muffin mug mulberry mule mural
muscle museum mushroom music mustard myself mystery nail name nap napkin
narrow nation native nature navy neat neck necklace necktie nectar needle
neon nephew nest net news newt nice nickel niece night nimble noble noise
nomad noodle north nose note notebook novel november number nurse nut
nutmeg nutshell nylon oak oar oasis oat oatmeal object oboe observe ocean
october octopus offer office oil oilcan olive onion onyx opal opera
opinion option orange orbit orchard orchid order oregano organ origin
osprey ostrich otter outback outdoor outfit outside oval oven owl owner
oxcart oxygen oyster pace pack package paddle paddock padlock page pagoda
paint paintbox palace palm pan pancake panda panel panther pants papaya
paper paprika parade parasol parcel parent park parka parkland parrot
parsley parsnip partner party passport pasta paste pastel pastry patch
path patio patrol pattern pavilion paw payday pea peace peach peacock peak
peanut pear pearl pebble pecan pedal pelican pen pencil penguin penknife
pepper perfume person pet petunia phone photo phrase piano pick pickle
picnic picture pie pigeon pigtail pilgrim pillar pillow pilot pinball
pinch pine pinecone pink pinwheel pioneer pipe piston pitch pizza place
plaid plane planet plank plant plate plateau platform platypus player
playpen plaza plenty plot plug plum plus plywood pocket poem poet polar
pole police polish polka pollen pond pony ponytail pool popcorn poplar
poppy popular porch port portrait position post postbox postcard postman
pot potato pottery pouch powder power practice prairie praise premium
press pretzel price pride primary print prism private prize program proud
prune pudding puddle puffin pull pulp pulse puma pump pumpkin punch pupil
puppet puppy purple purse pushcart puzzle pyramid quail quarter queen
quest question quick quiet quill quilt quiver quiz quote rabbit raccoon
race racket radar radio radish raft rail railroad railway rain rainbow
raincoat raindrop raisin rake rally ramp ranch random range rapid rattle
raven ravine razor rebel recipe record recycle red redwood reef reflect
refresh relax relay remedy remember remind repair repeat reply rescue
reunion reveal review reward rhyme ribbon rice rich riddle ride ridge ring
rinse ripple river riverbed road roadside roast robe robin robot rock
rocket rodeo roll roof rookie room rooster root rope rose rosebud rosemary
rotate rover row rowboat royal ruby rucksack rudder rug rugby ruler rumba
runway rural rustic saddle safari saffron sage sail sailboat sailor salad
salmon salon salsa salt saltbox salute sample sand sandal sandbank sandbox
sandwich sardine satin saturday sauce sauna savanna save sawdust sawmill
scale scallop scan scarf scenic school science scissors scone scoop
scooter score scout screen screw script scroll scuba sculpt seabird
seagrass seagull seahorse seal seaport search seashell seaside season seat
seaweed senior sequel sesame shade shadow shake shallow shape shark shed
sheep sheet shelf shell shelter sheriff shield shift shine ship shipyard
shirt shoe shoebox shoelace shop shore shorts shoulder shovel shower
showroom shrimp shrub shuffle shuttle sidecar sidewalk sight sign signal
signpost silent silk silver singer single siren sister skate sketch ski
skill skin skip skirt sky skylark skylight slate sled sleep sleeve slice
slide slim slipper slope slot smart smile smoke smooth snack snail snow
snowball snowdrop snowman soap soccer social sock soda sofa soft solar
soldier solid solo solve sombrero sonar song sorbet sound soup south space
spaniel spark sparrow speech speed spice spider spin spinach spiral spirit
splash split sponge spoon sport spot spray spread spring sprout spruce
square squash squid squirrel stable stadium staff stage stair stallion
stamp staple star stardust starfish station statue steam steel steep stem
stereo stew stick stilt stir stitch stock stone stool store stork storm
stove straw stream street stretch string stripe strong studio study style
sublime subway sugar suit suitcase summer summit sun sundial sunrise
sunset supper supply surf surface surprise sushi swamp swan sweater sweet
swift swim swing switch sword symbol symphony syrup system tablet taco
tadpole tag tail tailor talent tandem tango tank tape tart task taste
tavern taxi tea teacher teacup teal team teapot teaspoon temple tempo ten
tender tennis tent terrace terrier test thaw theme theory thermal thicket
thimble thistle thread thrive throne thumb thunder thursday ticket tide
tie tiger tight tile timber tin tip tire tissue toad toast today toffee
token tomato tomorrow tone tongue tonight tool toolbox tooth top topaz
topic torch tortoise toucan tour towel tower town toy track tractor
traffic trail train transit travel tray treasure treat tree treetop trek
trellis trend triangle tribe trick trim trio trip triple trombone trophy
tropical trot trout truck trumpet trunk tuba tube tuesday tugboat tulip
tuna tundra tunnel turbine turbo turkey turnip turtle tutor tuxedo twice
twig twin twist umbrella uncle unicorn uniform union unity universe unlock
unusual upbeat upgrade urban urchin vacant vacation valley valve van
vanilla variety vase vast vault vector veil velvet vendor verb verse
version vessel veteran villa village vine vinegar vineyard vintage violet
violin visa visual vital vivid vocal voice volcano volley volume voyage
waffle wagon walk walkway wall wallet walnut walrus waltz wander warbler
warm wash wasp watch water waterway wave wealth weather weave web wedding
weekend welcome wetland whale wheat wheel whisker whisper whistle widget
width wiggle wild willow wind windmill window windsock wing winner winter
wire wishbone witty wizard wolf wombat wonder wood wool word workshop
world wreath wren wrench wrist yacht yard yarn year yeast yodel yoga yoyo
yummy zebra zeppelin zest zigzag zinc zipper zodiac zone zoo zoom''';
