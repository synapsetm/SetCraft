#import "SetCraftTagBridge.h"

#include <fileref.h>
#include <tag.h>
#include <tpropertymap.h>
#include <tstringlist.h>
#include <audioproperties.h>
#include <mpegfile.h>
#include <aifffile.h>
#include <wavfile.h>
#include <id3v2tag.h>
#include <popularimeterframe.h>

@implementation SetCraftRawTags
@end


/// Liest den ersten Eintrag der Property-Map zu einem Schlüssel als NSString.
/// Gibt nil zurück, wenn der Schlüssel fehlt oder leer ist.
static NSString * _Nullable firstProperty(const TagLib::PropertyMap &props,
                                          const char *key) {
    auto it = props.find(key);
    if (it == props.end() || it->second.isEmpty()) {
        return nil;
    }
    TagLib::String value = it->second.front();
    if (value.isEmpty()) {
        return nil;
    }
    return [NSString stringWithUTF8String:value.toCString(true)];
}

static NSString * _Nullable nonEmptyString(const TagLib::String &s) {
    if (s.isEmpty()) {
        return nil;
    }
    return [NSString stringWithUTF8String:s.toCString(true)];
}

// MARK: - POPM (ID3)

/// Kennung, unter der SetCraft seinen POPM-Rahmen führt. Die Windows-Media-
/// Player-Konvention lesen Explorer, MusicBee, Mp3tag und foobar2000; ihr
/// Byte-Mapping (255/196/128/64/1) steht in SPEC.md.
static const char *const kOwnPOPMEmail = "Windows Media Player 9 Series";

/// Trägt das Format ID3-Rahmen? Dann gilt POPM statt der Property-Map-Felder.
static bool isID3Format(TagLib::File *file) {
    return dynamic_cast<TagLib::MPEG::File *>(file)
        || dynamic_cast<TagLib::RIFF::AIFF::File *>(file)
        || dynamic_cast<TagLib::RIFF::WAV::File *>(file);
}

/// ID3v2-Tag der Datei, `nullptr` bei Formaten ohne ID3. Bei MP3 legt
/// `create` den Tag an, falls er fehlt; AIFF und WAV liefern ihn immer.
static TagLib::ID3v2::Tag *id3v2TagOf(TagLib::File *file, bool create) {
    if (auto *mpeg = dynamic_cast<TagLib::MPEG::File *>(file)) {
        return mpeg->ID3v2Tag(create);
    }
    if (auto *aiff = dynamic_cast<TagLib::RIFF::AIFF::File *>(file)) {
        return aiff->tag();
    }
    if (auto *wav = dynamic_cast<TagLib::RIFF::WAV::File *>(file)) {
        return wav->ID3v2Tag();
    }
    return nullptr;
}

/// Eigener POPM-Rahmen (WMP-Kennung), sonst `nullptr`.
static TagLib::ID3v2::PopularimeterFrame *ownPOPM(TagLib::ID3v2::Tag *tag) {
    for (TagLib::ID3v2::Frame *frame : tag->frameList("POPM")) {
        auto *popm = dynamic_cast<TagLib::ID3v2::PopularimeterFrame *>(frame);
        if (popm && popm->email() == kOwnPOPMEmail) {
            return popm;
        }
    }
    return nullptr;
}

/// Rating-Byte zum Lesen: der eigene Rahmen, sonst der erste fremde —
/// so kommen Bewertungen aus anderen Programmen mit. 0 ohne POPM.
static NSInteger readPOPM(TagLib::ID3v2::Tag *tag) {
    if (!tag) {
        return 0;
    }
    if (auto *own = ownPOPM(tag)) {
        return own->rating();
    }
    for (TagLib::ID3v2::Frame *frame : tag->frameList("POPM")) {
        if (auto *popm = dynamic_cast<TagLib::ID3v2::PopularimeterFrame *>(frame)) {
            return popm->rating();
        }
    }
    return 0;
}

/// Setzt den eigenen POPM-Rahmen auf `value` (1–255) oder entfernt ihn (0).
/// Fremde Rahmen, etwa von Traktor, bleiben stehen; ein vorhandener
/// Wiedergabezähler im eigenen Rahmen auch.
static void writePOPM(TagLib::ID3v2::Tag *tag, NSInteger value) {
    if (!tag) {
        return;
    }
    TagLib::ID3v2::PopularimeterFrame *own = ownPOPM(tag);
    if (value <= 0) {
        if (own) {
            tag->removeFrame(own, true);
        }
        return;
    }
    if (!own) {
        own = new TagLib::ID3v2::PopularimeterFrame();
        own->setEmail(kOwnPOPMEmail);
        tag->addFrame(own);  // der Tag übernimmt den Rahmen
    }
    own->setRating((int)MIN(value, (NSInteger)255));
}


@implementation SetCraftTagBridge

+ (nullable SetCraftRawTags *)readTagsAtPath:(NSString *)path
                                     error:(NSError * _Nullable * _Nullable)error {
    TagLib::FileRef fileRef([path fileSystemRepresentation], true);
    if (fileRef.isNull() || !fileRef.tag()) {
        if (error) {
            *error = [NSError errorWithDomain:@"SetCraftTagBridge"
                                         code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"File could not be read"}];
        }
        return nil;
    }

    TagLib::Tag *tag = fileRef.tag();
    SetCraftRawTags *result = [SetCraftRawTags new];

    result.title       = nonEmptyString(tag->title());
    result.artist      = nonEmptyString(tag->artist());
    result.album       = nonEmptyString(tag->album());
    result.genre       = nonEmptyString(tag->genre());
    result.comment     = nonEmptyString(tag->comment());
    result.year        = (NSInteger)tag->year();
    result.trackNumber = (NSInteger)tag->track();

    // BPM und Key über die Property-Map (formatübergreifend).
    TagLib::PropertyMap props = fileRef.file()->properties();
    result.bpm        = firstProperty(props, "BPM");
    result.initialKey = firstProperty(props, "INITIALKEY");
    // Label: ID3 TPUB ↔ PropertyMap "LABEL" (Format-übergreifend); manche
    // Dateien hinterlegen den Wert stattdessen unter "PUBLISHER".
    NSString *labelValue = firstProperty(props, "LABEL");
    if (labelValue == nil) {
        labelValue = firstProperty(props, "PUBLISHER");
    }
    result.label      = labelValue;

    // Rating neben dem Kommentar-Präfix: POPM bei ID3, sonst die Felder der
    // Property-Map. Die Auslegung (Skalen, Vorrang) macht Swift.
    result.popmRating     = readPOPM(id3v2TagOf(fileRef.file(), false));
    result.ratingText     = firstProperty(props, "RATING");
    result.fmpsRatingText = firstProperty(props, "FMPS_RATING");

    TagLib::AudioProperties *audio = fileRef.audioProperties();
    if (audio) {
        result.durationSeconds = audio->lengthInMilliseconds() / 1000.0;
        result.sampleRate      = audio->sampleRate();
        result.bitrate         = audio->bitrate();
    }

    return result;
}

// MARK: - Write

static TagLib::String tagString(NSString *s) {
    if (s.length == 0) {
        return TagLib::String();
    }
    return TagLib::String([s UTF8String], TagLib::String::UTF8);
}

/// Setzt oder entfernt einen Eintrag in einer PropertyMap.
/// Leerer String → Eintrag wird entfernt.
static void setOrErase(TagLib::PropertyMap &props, const char *key, NSString *value) {
    if (value.length == 0) {
        props.erase(key);
    } else {
        props.replace(key, TagLib::StringList(tagString(value)));
    }
}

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
                  error:(NSError * _Nullable * _Nullable)error {

    TagLib::FileRef fileRef([path fileSystemRepresentation], false);
    if (fileRef.isNull() || !fileRef.tag()) {
        if (error) {
            *error = [NSError errorWithDomain:@"SetCraftTagBridge"
                                         code:2
                                     userInfo:@{NSLocalizedDescriptionKey: @"File is not writable"}];
        }
        return NO;
    }

    TagLib::Tag *tag = fileRef.tag();
    tag->setTitle(tagString(title));
    tag->setArtist(tagString(artist));
    tag->setAlbum(tagString(album));
    tag->setGenre(tagString(genre));
    tag->setComment(tagString(comment));

    // BPM und Key über PropertyMap → wird je Format in das passende
    // Frame/Atom übersetzt (TBPM/BPM/tmpo bzw. TKEY/INITIALKEY/Freeform).
    TagLib::PropertyMap props = fileRef.file()->properties();
    setOrErase(props, "BPM", bpm);
    setOrErase(props, "INITIALKEY", initialKey);
    setOrErase(props, "LABEL", label);
    const bool id3 = isID3Format(fileRef.file());
    if (!id3) {
        // FLAC: Vorbis-Felder; M4A: Freeform-Atome (----:com.apple.iTunes:…).
        setOrErase(props, "RATING", ratingText);
        setOrErase(props, "FMPS_RATING", fmpsRatingText);
    }
    fileRef.file()->setProperties(props);
    if (id3) {
        // Nach setProperties: POPM steht nicht in der Property-Map und
        // bleibt dort unangetastet; gesetzt wird er direkt am ID3v2-Tag.
        writePOPM(id3v2TagOf(fileRef.file(), true), popm);
    }

    if (!fileRef.save()) {
        if (error) {
            *error = [NSError errorWithDomain:@"SetCraftTagBridge"
                                         code:3
                                     userInfo:@{NSLocalizedDescriptionKey: @"TagLib could not save the file"}];
        }
        return NO;
    }

    return YES;
}

@end
