#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Roh-Metadaten einer Audiodatei, gelesen via TagLib.
/// Eigenschaften, die in der Datei fehlen, sind `nil` bzw. 0.
/// Der Kommentar ist roh (inkl. eines eventuellen Sterne-Präfixes); das
/// Parsen übernimmt der Swift-Layer.
@interface SetCraftRawTags : NSObject

@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, copy, nullable) NSString *artist;
@property (nonatomic, copy, nullable) NSString *album;
@property (nonatomic, copy, nullable) NSString *genre;
@property (nonatomic, copy, nullable) NSString *comment;
@property (nonatomic, assign) NSInteger year;
@property (nonatomic, assign) NSInteger trackNumber;

/// BPM als String, falls in den Datei-Tags hinterlegt (z. B. "174").
@property (nonatomic, copy, nullable) NSString *bpm;

/// Initialer Key (Camelot oder roh), z. B. "8A".
@property (nonatomic, copy, nullable) NSString *initialKey;

/// Label / Publisher (TPUB / "LABEL" Frame), falls hinterlegt.
@property (nonatomic, copy, nullable) NSString *label;

/// POPM-Wert (0–255), 0 = kein POPM-Rahmen. Nur ID3 (MP3, AIFF, WAV).
/// Bevorzugt der Rahmen mit der WMP-Kennung („Windows Media Player 9
/// Series"), sonst der erste vorhandene. In Sterne rechnet Swift um.
@property (nonatomic, assign) NSInteger popmRating;

/// Rohwerte der Rating-Felder aus der Property-Map: `RATING` und
/// `FMPS_RATING` (FLAC, M4A; bei ID3 nur, wenn ein anderes Programm sie als
/// TXXX abgelegt hat). Die Skalen sind uneinheitlich — die Auslegung macht
/// Swift (`RatingTags`).
@property (nonatomic, copy, nullable) NSString *ratingText;
@property (nonatomic, copy, nullable) NSString *fmpsRatingText;

@property (nonatomic, assign) double durationSeconds;
@property (nonatomic, assign) NSInteger sampleRate;
@property (nonatomic, assign) NSInteger bitrate;

@end


/// Dünne Objective-C++-Brücke über TagLib.
/// Liest und schreibt Metadaten auf Dateipfaden. Der Aufrufer (Swift) ist
/// für Sandbox-Zugriff, atomares Schreiben (Temp + Rename) und das
/// Serialisieren von Schreibzugriffen verantwortlich.
@interface SetCraftTagBridge : NSObject

/// Liest alle für die App relevanten Tag-Felder. Gibt `nil` zurück, wenn die
/// Datei nicht geöffnet werden kann.
+ (nullable SetCraftRawTags *)readTagsAtPath:(NSString *)path
                                     error:(NSError * _Nullable * _Nullable)error;

/// Schreibt den vollständigen gewünschten Tag-Zustand zurück in die Datei.
/// Leere Strings entfernen das jeweilige Feld; der Aufrufer hat den Sterne-
/// Präfix bereits in den Kommentar eingebaut.
///
/// Rating ausserhalb des Kommentars, je nach Format:
/// - ID3 (MP3, AIFF, WAV): `popm` setzt den eigenen POPM-Rahmen (WMP-
///   Kennung), 0 entfernt ihn. Fremde POPM-Rahmen bleiben unberührt.
///   `ratingText`/`fmpsRatingText` werden ignoriert — kein TXXX-Duplikat.
/// - Alle anderen (FLAC, M4A): `ratingText` → `RATING`, `fmpsRatingText` →
///   `FMPS_RATING`, leer entfernt das Feld. `popm` wird ignoriert.
/// Diese Methode arbeitet **direkt** auf `path` — Atomarität (Temp +
/// Rename) muss der Swift-Layer sicherstellen.
+ (BOOL)writeTagsAtPath:(NSString *)path
                  title:(NSString *)title
                 artist:(NSString *)artist
                  album:(NSString *)album
                  genre:(NSString *)genre
                comment:(NSString *)comment
                    bpm:(NSString *)bpm
             initialKey:(NSString *)initialKey
                  label:(NSString *)label
                   popm:(NSInteger)popm
             ratingText:(NSString *)ratingText
         fmpsRatingText:(NSString *)fmpsRatingText
                  error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
