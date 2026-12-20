# ScanApp

Een scan-app voor de iPhone, gemaakt om volledig met VoiceOver te gebruiken. Er is geen paginalimiet en alles blijft op je iPhone.

## Wat de app doet

- Gesproken aanwijzingen via VoiceOver: Hoger, Lager, Naar links, Naar rechts, Naar voren, Naar achteren, Stil houden en Geen papier.
- Pieptonen: hoe hoger de toon, hoe beter het papier in beeld is.
- Automatische foto zodra de pagina volledig in beeld en stil is. Met de knop "Foto nemen" of de magische tik neem je zelf een foto.
- Vanzelf naar de volgende pagina zodra je het papier wisselt. In de instellingen kun je dit vervangen door een knop.
- Na elke pagina een kort signaal, bijvoorbeeld "Pagina 12".
- Onscherpe, afgesneden of lege pagina's worden niet bewaard. Je hoort meteen een waarschuwing. Met "Toch bewaren" bewaar je zo'n pagina toch.
- Bijsnijden, perspectief corrigeren, rechtzetten en contrast verbeteren.
- Een open boek splitsen in twee pagina's. Dat zet je aan in de instellingen.
- Een pdf in de app Bestanden, onder Op mijn iPhone, ScanApp. Delen als pdf of als losse afbeeldingen, bijvoorbeeld naar OneDrive.
- Siri: "Start een scan met ScanApp".

## Gebaren tijdens het scannen

- Magische tik (twee keer tikken met twee vingers): neemt een foto.
- Schrobgebaar (met twee vingers een Z tekenen): stopt de scan en bewaart de pdf.

## Hoe de app gebouwd wordt (zonder Mac)

Bij elke push naar GitHub doet GitHub Actions het volgende op een gratis Mac in de cloud:

1. De tests draaien.
2. De app wordt gebouwd.
3. Het bestand `ScanApp.ipa` wordt klaargezet bij die run, onder "Artifacts".

Downloaden vanaf je Windows-pc:

```powershell
gh run download --repo JordyDew/ScanApp --name ScanApp-ipa --dir ipa
```

## Installeren op je iPhone met AltStore (gratis)

Dit doe je één keer:

1. Installeer iTunes en iCloud voor Windows van de website van Apple. Neem niet de versies uit de Microsoft Store.
2. Installeer AltServer vanaf altstore.io en start het. Er verschijnt een icoon rechtsonder in de taakbalk.
3. Sluit je iPhone met een kabel aan en tik op de iPhone op "Vertrouw".
4. Zet op de iPhone de ontwikkelaarsmodus aan. Die vind je in Instellingen, Privacy en beveiliging, Ontwikkelaarsmodus. De iPhone herstart daarna. Bevestig na de herstart met "Zet aan".
5. Klik op het AltServer-icoon, kies "Install AltStore", kies je iPhone en vul je Apple ID in.
6. Vertrouw AltStore op je iPhone. Ga naar Instellingen, Algemeen, VPN en apparaatbeheer, kies je Apple ID en dan Vertrouw.

ScanApp installeren of bijwerken:

1. Zet `ScanApp.ipa` op je iPhone, bijvoorbeeld via OneDrive, en bewaar het in Bestanden.
2. Open AltStore, ga naar "Mijn apps", kies de knop "Voeg toe" (het plusteken) en kies `ScanApp.ipa`.
3. Of op de pc: klik met de rechtermuisknop op het AltServer-icoon, kies "Sideload .ipa" en kies het bestand.

Een gratis Apple ID ondertekent een app voor 7 dagen. AltStore vernieuwt ScanApp vanzelf via wifi zolang AltServer op je pc draait en je iPhone op hetzelfde netwerk zit. Je kunt ook zelf vernieuwen in AltStore, onder "Mijn apps", met "Vernieuw alles". Verwijder ScanApp nooit voor je een nieuwe versie installeert, anders ben je je scans kwijt.

AltStore telt mee als één van de 3 apps die een gratis Apple ID toestaat.

## Bekende beperkingen van deze eerste versie

- De drempels voor onscherp en leeg zijn nog niet getest met echte scans. Na je eerste tests stel ik ze bij.
- Er is nog geen tekstherkenning, dus ook geen doorzoekbare pdf. Dat komt later.
- Siri herkent alleen zinnen met de naam van de app, zoals "Start een scan met ScanApp". Wil je een eigen zin, maak dan in de app Opdrachten een opdracht met de actie "Start een scan".
