-- Blocked words for the name filter, on top of the ones in server/config.lua (NameFilter).
-- Turn this list off with NameFilter.useList = false, or let single words through with NameFilter.allow.
--
-- From https://github.com/dsojevic/profanity-list, changed: words that are part of real first or last names were
-- moved to "words" or left out, and so were terms that aren't insulting.
--
-- MIT License
--
-- Copyright (c) 2021 David Sojevic
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in all
-- copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
-- SOFTWARE.

BlockedNames = {
    -- Blocked anywhere in the name, also split over first and last name
    anywhere = [[
        acrotomophile acrotomophilia alabamahotpocket alabamatunamelt alaskanpipeline algophile algophilia
        analassassin analastronaut anilingus apeshit apotemnophile apotemnophilia arsebandit arsehole
        assbandit asshole autoerotic babybatter babygravy babyjuice ballbatter ballcuzi ballgag ballgravy
        ballkicking balllicking ballsack ballsucking bangbros bangbus barelylegal bastinado battyboi
        battyboy beaners beanflicker beanqueen beastiality beavercleaver beaverlips beestiality bestiality
        bigboobs bigcock bigknockers bigtits birdlock bitch blackcock blowjob blowyourload bluewaffle
        blumpkin bollocks bonesmuggler bootybuffer bootycall breasts brownieking browniequeen brownpiper
        brownshower buddhahead bufter bufty bugger bukkake bulldyke bulletvibe bullshit bumboy bumchum
        bumdriller bumholeengineer bumpilot bumpirate bumrider bumrobber bumrustler buttboy buttholeengineer
        buttpilot buttpirate buttrider buttrobber buttrustler cameljockey cameljockies cameltoe
        canadianporchswing carpetmuncher cheeseeatingsurrendermonkey chichiman chickenqueen chingchong
        chinks chinky chocolaterosebud cholerophile cholerophilia cialis circlejerk clevelandaccordion
        clevelandhotwaffle clevelandsteamer clitoris cloverclamp clunge clusterfuck cockpipecosmonaut
        cockstructionworker coimetrophile coimetrophilia coprolagnia coprophile coprophilia cornhole
        craftybutcher creampie cumshot cunnilingus cuntboy cunts currymuncher darkey darkie daterape
        deepthroat dendrophile dendrophilia dickgirl dildo dingleberries dingleberry dirtypillows
        dirtysanchez dishabiliophile dishabiliophilia doggiestyle doggystyle dogshit dogstyle dominatrix
        dommes donkeypunch donutmuncher donutpuncher dooncoon doublepenetration dpaction dryhump dunecoon
        dutchrudder dystychiphile dystychiphilia edgeplay ejaculate ejaculating ejaculation electroplay
        emetophile emetophilia eskimotrebuchet eyetie fagbomb faggot fagot felching fellating fellatio
        figging fingerbang fisting footjob frenchrudder frogeater frottage frotting fucken fucker fuckhead
        fuckin fucks fucktard fuckwad fuckwhit fuckwit fudgepacker futanari gangbang gaysex genitals
        genitorture gerontophile gerontophilia giantcock ginjockey ginjocky girlontop goatcx goatse
        goldenshower golliwog gollywog gookeye gookie gooks gooky goregasm grayqueen greaseball greyqueen
        groupsex gspot handjob hickoryswitch hippophile hippophilia homoerotic honkey honkies honky
        horseshit hotcarl hotrichard hugecock humping impactplay jackoff jailbait jellydonut jerkmate
        jerkoff jigaboo jiggerboo juggs junglebunny kennebunkportsurprise kentuckyklondike
        kentuckytractorpuller kittypuncher knobbing krauts kunts kynophile kynophilia ladyboy
        leatherrestraint leatherstraightjacket lemonparty leningradsteamer lezzie lightinthefedora
        lightintheloafers limpwristed lovemaking malesquirting massivecock masterbate masturbate
        masturbating masturbation mayonnaisemonkey mayonnaisemonkies meatmasseuse meatspin menageatrois
        menagesatrois menophile menophilia mexicanpancake milwaukeeblizzard missionaryposition
        mississippibirdbath moundofvenus mrhands muffdiver muffdiving musclemary mvtube nambla necrophile
        necrophilia neonazi nigerianhurricane nigga nigger niggs nignog nimpho nippleclamp nipples nudity
        nutten nympho oklahomo omorashi onecuptwogirls onejaroneman onemanonejar onlyfans orgasm paedobear
        paedophile paedophilia painslut panamanianpettingzoo panties parthenophile parthenophilia pedobear
        pedophile pedophilia pegging peterpuffer petrolsniffer phagophile phagophilia pieceofshit
        piecesofshit pikeys pissedoff pissing pissoff pisspig pleasurechest pnigerophile pnigerophilia
        pnigophile pnigophilia poinephile poinephilia ponyplay poontang poopchute pornhub porno potatoqueen
        princealbertpiercing proctophile proctophilia pubes punani punany pussy queaf queef ragheads
        ragingboner ramenyarmulke rectum retard reversecowgirl rhabdophile rhabdophilia rhypophile
        rhypophilia ricequeen rimjob rimming ringraider rustytrombone scatophile scatophilia schlong
        scissoring seplophile seplophilia shavedbeaver sheepshagger shemale shibari shithead shitty shlong
        shrimping skittleharvest skittlesharvest slanteye snatch sodding sodoff sodomise sodomist sodomize
        sodomy spastic spearchucker spicks spics spicygringo splooge spooge spunk strapon strappado suastika
        svastika swampguinea swastika switchhitter taphephile taphephilia teabagged teabagging tgirl
        threesome throating throbbingboner throbbingcock thumbzilla titties titty topless tosser towelhead
        trannie tranny traumatophile traumatophilia tribadism tribbing tubgirl twogirlsonecup urethraplay
        urophile urophilia vagina venusmound vibrator violetwand vorarephile vorarephilia voyeurweb
        wagonburner waxplay wetback wetdream whigger whitepower whore wiitwd wolfbagging worldsex
        wrappingmen wrinkledstarfish xhamster xtube xvideos xyrophile xyrophilia yellowshower zipperhead
        zippocat zoophile zoophilia
    ]],

    -- Blocked only as a whole word
    words = [[
        anal anus arse ass bastard bdsm bellend boob chink cissie clit cock cum cunt ddlg domme fag fuck
        gook grope horny incest jizz kike kunt lesbo mdlb nude paki penis poof porn quim raghead rape raping
        rapist sex shit spic spick tits twat twink viagra wank wanker wigga wog wogs xnxx xxx
    ]],
}
