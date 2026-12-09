// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hindi (`hi`).
class AppLocalizationsHi extends AppLocalizations {
  AppLocalizationsHi([String locale = 'hi']) : super(locale);

  @override
  String get guest => 'अतिथि';

  @override
  String get browse => 'ब्राउज़ करें';

  @override
  String get search => 'खोजें';

  @override
  String get library => 'लाइब्रेरी';

  @override
  String get lyrics => 'गीतों के बोल';

  @override
  String get settings => 'सेटिंग्स';

  @override
  String get genre_categories_filter => 'श्रेणियों या जानरों को फिल्टर करें...';

  @override
  String get genre => 'जानर';

  @override
  String get personalized => 'व्यक्तिगत';

  @override
  String get featured => 'विशेष रुप से प्रदर्शित';

  @override
  String get new_releases => 'नई रिलीज़';

  @override
  String get songs => 'गाने';

  @override
  String get music => 'Music';

  @override
  String playing_track(Object track) {
    return '$track चल रहा है';
  }

  @override
  String queue_clear_alert(Object track_length) {
    return 'यह मौजूदा कतार को साफ़ कर देगा। $track_length ट्रैक हटा दिए जाएंगे\nक्या आप जारी रखना चाहते हैं?';
  }

  @override
  String get load_more => 'और लोड करें';

  @override
  String get playlists => 'प्लेलिस्ट';

  @override
  String get artists => 'कलाकार';

  @override
  String get albums => 'एल्बम';

  @override
  String get tracks => 'ट्रैक';

  @override
  String get downloads => 'डाउनलोड';

  @override
  String get filter_playlists => 'अपनी प्लेलिस्टों को फ़िल्टर करें...';

  @override
  String get liked_tracks => 'पसंदीदा ट्रैक';

  @override
  String get liked_tracks_description => 'आपके सभी पसंदीदा ट्रैक';

  @override
  String get playlist => 'प्लेलिस्ट';

  @override
  String get create_a_playlist => 'एक प्लेलिस्ट बनाएं';

  @override
  String get update_playlist => 'प्लेलिस्ट अपडेट करें';

  @override
  String get create => 'बनाएं';

  @override
  String get cancel => 'रद्द करें';

  @override
  String get update => 'अपडेट करें';

  @override
  String get playlist_name => 'प्लेलिस्ट का नाम';

  @override
  String get name_of_playlist => 'प्लेलिस्ट का नाम';

  @override
  String get description => 'विवरण';

  @override
  String get public => 'सार्वजनिक';

  @override
  String get collaborative => 'सहयोगी';

  @override
  String get search_local_tracks => 'स्थानीय ट्रैक खोजें...';

  @override
  String get play => 'चलाएँ';

  @override
  String get delete => 'हटाएँ';

  @override
  String get none => 'कोई नहीं';

  @override
  String get sort_a_z => 'A-Z सॉर्ट करें';

  @override
  String get sort_z_a => 'Z-A सॉर्ट करें';

  @override
  String get sort_artist => 'कलाकार के अनुसार सॉर्ट करें';

  @override
  String get sort_album => 'एल्बम के अनुसार सॉर्ट करें';

  @override
  String get sort_duration => 'समय के आधार पर क्रमबद्ध करें';

  @override
  String get sort_tracks => 'ट्रैक को सॉर्ट करें';

  @override
  String currently_downloading(Object tracks_length) {
    return 'वर्तमान में डाउनलोड हो रहा है ($tracks_length)';
  }

  @override
  String get cancel_all => 'सभी को रद्द करें';

  @override
  String get filter_artist => 'कलाकारों को फ़िल्टर करें...';

  @override
  String followers(Object followers) {
    return '$followers फॉलोअर्स';
  }

  @override
  String get add_artist_to_blacklist => 'काल सूची में कलाकार जोड़ें';

  @override
  String get top_tracks => 'शीर्ष ट्रैक';

  @override
  String get fans_also_like => 'फैंस भी पसंद करते हैं';

  @override
  String get loading => 'लोड हो रहा है...';

  @override
  String get artist => 'कलाकार';

  @override
  String get blacklisted => 'काल सूची में है';

  @override
  String get following => 'फॉलो करना';

  @override
  String get follow => 'फॉलो करें';

  @override
  String get artist_url_copied => 'कलाकार URL क्लिपबोर्ड पर कॉपी हुआ';

  @override
  String added_to_queue(Object tracks) {
    return '$tracks ट्रैक कतार में जोड़े गए';
  }

  @override
  String get filter_albums => 'एल्बमों को फ़िल्टर करें...';

  @override
  String get synced => 'सिंक किया गया';

  @override
  String get plain => 'सादा';

  @override
  String get shuffle => 'शफल';

  @override
  String get search_tracks => 'ट्रैक खोजें...';

  @override
  String get released => 'जारी हुआ';

  @override
  String error(Object error) {
    return 'त्रुटि $error';
  }

  @override
  String get title => 'शीर्षक';

  @override
  String get time => 'समय';

  @override
  String get more_actions => 'अधिक कार्रवाई';

  @override
  String download_count(Object count) {
    return 'डाउनलोड ($count)';
  }

  @override
  String add_count_to_playlist(Object count) {
    return '($count) को प्लेलिस्ट में जोड़ें';
  }

  @override
  String add_count_to_queue(Object count) {
    return '($count) को कतार में जोड़ें';
  }

  @override
  String play_count_next(Object count) {
    return '($count) अगले में चलाएँ';
  }

  @override
  String get album => 'एल्बम';

  @override
  String copied_to_clipboard(Object data) {
    return '$data क्लिपबोर्ड पर कॉपी किया गया';
  }

  @override
  String add_to_following_playlists(Object track) {
    return '$track को निम्नलिखित प्लेलिस्ट में जोड़ें';
  }

  @override
  String get add => 'जोड़ें';

  @override
  String added_track_to_queue(Object track) {
    return '$track को कतार में जोड़ दिया गया';
  }

  @override
  String get add_to_queue => 'कतार में जोड़ें';

  @override
  String track_will_play_next(Object track) {
    return '$track अगले में चलेगा';
  }

  @override
  String get play_next => 'अगले में चलाएँ';

  @override
  String removed_track_from_queue(Object track) {
    return '$track को कतार से हटा दिया गया';
  }

  @override
  String get remove_from_queue => 'कतार से हटाएँ';

  @override
  String get remove_from_favorites => 'पसंदीदा से हटाएँ';

  @override
  String get add_to_favorites => 'Add to favorites';

  @override
  String get save_as_favorite => 'पसंदीदा के रूप में सहेजें';

  @override
  String get add_to_playlist => 'प्लेलिस्ट में जोड़ें';

  @override
  String get remove_from_playlist => 'प्लेलिस्ट से हटाएँ';

  @override
  String get add_to_blacklist => 'ब्लैकलिस्ट में जोड़ें';

  @override
  String get remove_from_blacklist => 'ब्लैकलिस्ट से हटाएँ';

  @override
  String get share => 'साझा करें';

  @override
  String get slide_to_seek => 'आगे या पीछे खोजने के लिए स्लाइड करें';

  @override
  String get shuffle_playlist => 'प्लेलिस्ट शफल करें';

  @override
  String get unshuffle_playlist => 'अनशफल प्लेलिस्ट';

  @override
  String get previous_track => 'पिछला ट्रैक';

  @override
  String get next_track => 'अगला ट्रैक';

  @override
  String get pause_playback => 'वापसी बंद करें';

  @override
  String get resume_playback => 'पुनः चलाना';

  @override
  String get loop_track => 'लूप ट्रैक';

  @override
  String get no_loop => 'कोई लूप नहीं';

  @override
  String get repeat_playlist => 'प्लेलिस्ट दोहराएं';

  @override
  String get queue => 'कतार';

  @override
  String get watch_video => 'Watch video';

  @override
  String get alternative_track_sources => 'वैकल्पिक ट्रैक स्रोत';

  @override
  String get download_track => 'ट्रैक डाउनलोड करें';

  @override
  String tracks_in_queue(Object tracks) {
    return '$tracks ट्रैक कतार में हैं';
  }

  @override
  String get clear_all => 'सभी हटाएं';

  @override
  String get show_hide_ui_on_hover => 'होवर पर यूआई दिखाएँ/छिपाएँ';

  @override
  String get always_on_top => 'हमेशा ऊपर हो';

  @override
  String get download_location => 'डाउनलोड स्थान';

  @override
  String get local_library => 'स्थानीय पुस्तकालय';

  @override
  String get add_library_location => 'पुस्तकालय में जोड़ें';

  @override
  String get remove_library_location => 'पुस्तकालय से हटाएं';

  @override
  String get account => 'खाता';

  @override
  String get logout => 'लॉगआउट';

  @override
  String get logout_of_this_account => 'इस खाते से लॉगआउट करें';

  @override
  String get language_region => 'भाषा और क्षेत्र';

  @override
  String get language => 'भाषा';

  @override
  String get system_default => 'सिस्टम डिफ़ॉल्ट';

  @override
  String get market_place_region => 'मार्केटप्लेस क्षेत्र';

  @override
  String get recommendation_country => 'सिफ़ारिश देने वाला देश';

  @override
  String get appearance => 'दिखने में';

  @override
  String get layout_mode => 'लेआउट मोड';

  @override
  String get override_layout_settings =>
      'ओवरराइड रेस्पॉन्सिव लेआउट मोड सेटिंग्स';

  @override
  String get adaptive => 'अनुकूल';

  @override
  String get compact => 'कॉम्पैक्ट';

  @override
  String get extended => 'विस्तृत';

  @override
  String get theme => 'थीम';

  @override
  String get dark => 'डार्क';

  @override
  String get light => 'लाइट';

  @override
  String get system => 'सिस्टम';

  @override
  String get accent_color => 'अक्षरशैली का रंग';

  @override
  String get theme_transition => 'Theme transition';

  @override
  String get theme_transition_description =>
      'Fade the color palette when the theme changes';

  @override
  String get theme_transition_duration => 'Transition duration';

  @override
  String get splash => 'Splash Screen';

  @override
  String get splash_animation => 'Animation';

  @override
  String get splash_animation_none => 'None';

  @override
  String get splash_animation_fade => 'Fade';

  @override
  String get splash_animation_scale => 'Scale';

  @override
  String get splash_animation_slide => 'Slide';

  @override
  String get splash_duration => 'Duration';

  @override
  String get splash_themed_background => 'Themed background';

  @override
  String get splash_themed_background_description =>
      'Use the active theme color behind the logo';

  @override
  String get splash_custom_logo => 'Custom logo';

  @override
  String get splash_custom_background => 'Custom background';

  @override
  String get splash_no_custom_file => 'Default';

  @override
  String get splash_pick_image => 'Pick image';

  @override
  String get splash_clear => 'Clear';

  @override
  String get sync_album_color => 'एल्बम का रंग सिंक करें';

  @override
  String get sync_album_color_description =>
      'एल्बम कला का प्रधान रंग एक्सेंट रंग के रूप में उपयोग किया जाता है';

  @override
  String get playback => 'प्लेबैक';

  @override
  String get audio_quality => 'ऑडियो क्वालिटी';

  @override
  String get high => 'उच्च';

  @override
  String get low => 'निम्न';

  @override
  String get pre_download_play => 'पूर्वावत डाउनलोड और प्ले करें';

  @override
  String get pre_download_play_description =>
      'ऑडियो स्ट्रीमिंग की बजाय बाइट्स डाउनलोड करें और बजाय में प्ले करें (उच्च बैंडविड्थ उपयोगकर्ताओं के लिए सिफारिश किया जाता है)';

  @override
  String get skip_non_music =>
      'गाने के अलावा सेगमेंट्स को छोड़ें (स्पॉन्सरब्लॉक)';

  @override
  String get blacklist_description => 'ब्लैकलिस्ट में शामिल ट्रैक और कलाकार';

  @override
  String get wait_for_download_to_finish =>
      'वर्तमान डाउनलोड समाप्त होने तक कृपया प्रतीक्षा करें';

  @override
  String get desktop => 'डेस्कटॉप';

  @override
  String get close_behavior => 'बंद करने का व्यवहार';

  @override
  String get close => 'बंद करें';

  @override
  String get minimize_to_tray => 'ट्रे में कम करें';

  @override
  String get volume_control => 'Volume control';

  @override
  String get volume_control_always => 'Always visible';

  @override
  String get volume_control_hover => 'Show on hover';

  @override
  String get volume_control_hidden => 'Hidden';

  @override
  String get show_tray_icon => 'सिस्टम ट्रे आइकन दिखाएं';

  @override
  String get about => 'के बारे में';

  @override
  String get u_love_spotube => 'हम जानते हैं कि आप Spotube से प्यार करते हैं';

  @override
  String get check_for_updates => 'अपडेट के लिए जाँच करें';

  @override
  String get about_spotube => 'Spotube के बारे में';

  @override
  String get blacklist => 'ब्लैकलिस्ट';

  @override
  String get please_sponsor => 'कृपया स्पॉन्सर / डोनेट करें';

  @override
  String get spotube_description =>
      'Spotube, एक हल्का, सभी प्लेटफॉर्मों पर चलने वाला, मुफ्त स्पॉटिफाई क्लाइंट';

  @override
  String get version => 'संस्करण';

  @override
  String get build_number => 'बिल्ड नंबर';

  @override
  String get founder => 'संस्थापक';

  @override
  String get repository => 'भण्डार';

  @override
  String get bug_issues => 'बग+मुद्दे';

  @override
  String get made_with => 'बांग्लादेश🇧🇩 में दिल से बनाया गया';

  @override
  String get kingkor_roy_tirtho => 'किंगकोर रॉय तिर्थो';

  @override
  String copyright(Object current_year) {
    return '© 2021-$current_year किंगकोर रॉय तिर्थो';
  }

  @override
  String get license => 'लाइसेंस';

  @override
  String get credentials_will_not_be_shared_disclaimer =>
      'चिंता न करें, आपके क्रेडेंशियल किसी भी तरह से नहीं एकत्रित या साझा किए जाएंगे';

  @override
  String get know_how_to_login => 'इसे कैसे करें पता नहीं?';

  @override
  String get follow_step_by_step_guide => 'कदम से कदम गाइड के साथ चलें';

  @override
  String cookie_name_cookie(Object name) {
    return '$name कुकी';
  }

  @override
  String get fill_in_all_fields => 'कृपया सभी फ़ील्ड भरें';

  @override
  String get submit => 'सबमिट';

  @override
  String get exit => 'बाहर निकलें';

  @override
  String get previous => 'पिछला';

  @override
  String get next => 'अगला';

  @override
  String get done => 'किया हुआ';

  @override
  String get step_1 => '1 चरण';

  @override
  String get first_go_to => 'पहले, जाएं';

  @override
  String get something_went_wrong => 'कुछ गलत हो गया';

  @override
  String get piped_instance => 'पाइप्ड सर्वर';

  @override
  String get piped_description => 'पाइप किए गए सर्वर';

  @override
  String get piped_warning =>
      'गानों का मिलान करने के लिए उपयोग किए जाते हैं, हो सकता है कि उनमें से कुछ के साथ ठीक से काम न करें इसलिए अपने जोखिम पर उपयोग करें';

  @override
  String get invidious_instance => 'इन्विडियस सर्वर इंस्टेंस';

  @override
  String get invidious_description =>
      'ट्रैक मिलान के लिए इन्विडियस सर्वर इंस्टेंस';

  @override
  String get invidious_warning =>
      'कुछ इंस्टेंस अच्छी तरह से काम नहीं कर सकते। अपने जोखिम पर उपयोग करें';

  @override
  String get generate => 'उत्पन्न करें';

  @override
  String track_exists(Object track) {
    return 'ट्रैक $track पहले से मौजूद है';
  }

  @override
  String get replace_downloaded_tracks => 'सभी डाउनलोड किए गए ट्रैक्स को बदलें';

  @override
  String get skip_download_tracks => 'सभी डाउनलोड किए गए ट्रैक्स को छोड़ें';

  @override
  String get do_you_want_to_replace =>
      'क्या आप मौजूदा ट्रैक को बदलना चाहते हैं?';

  @override
  String get replace => 'बदलें';

  @override
  String get skip => 'छोड़ें';

  @override
  String select_up_to_count_type(Object count, Object type) {
    return '$count $type तक चुनें';
  }

  @override
  String get select_genres => 'जान्र चुनें';

  @override
  String get add_genres => 'जान्र जोड़ें';

  @override
  String get country => 'देश';

  @override
  String get stations => 'Stations';

  @override
  String get filter_stations => 'Filter stations';

  @override
  String get no_saved_stations =>
      'Save a station with the heart on the Radio page and it shows up here.';

  @override
  String get number_of_tracks_generate => 'उत्पन्न करने के लिए ट्रैक की संख्या';

  @override
  String get acousticness => 'ध्वनिकता';

  @override
  String get danceability => 'नृत्यता';

  @override
  String get energy => 'ऊर्जा';

  @override
  String get instrumentalness => 'आलापिकता';

  @override
  String get liveness => 'जीवंतता';

  @override
  String get loudness => 'शोर';

  @override
  String get speechiness => 'बोलचालता';

  @override
  String get valence => 'मनोदयता';

  @override
  String get popularity => 'लोकप्रियता';

  @override
  String get key => 'कुंजी';

  @override
  String get duration => 'अवधि (सेकंड)';

  @override
  String get tempo => 'गति (BPM)';

  @override
  String get mode => 'मोड';

  @override
  String get time_signature => 'समय छाप';

  @override
  String get short => 'संक्षेप';

  @override
  String get medium => 'मध्यम';

  @override
  String get long => 'लंबा';

  @override
  String get min => 'न्यूनतम';

  @override
  String get max => 'अधिकतम';

  @override
  String get target => 'लक्ष्य';

  @override
  String get moderate => 'मध्यम';

  @override
  String get deselect_all => 'सभी को अचयनित करें';

  @override
  String get select_all => 'सभी को चुनें';

  @override
  String get are_you_sure => 'क्या आपको यकीन है?';

  @override
  String get generating_playlist => 'आपकी कस्टम प्लेलिस्ट बनाई जा रही है...';

  @override
  String selected_count_tracks(Object count) {
    return '$count ट्रैक्स चयनित हैं';
  }

  @override
  String get download_warning =>
      'यदि आप सभी ट्रैक्स को बल्क में डाउनलोड करते हैं, तो आप स्पष्ट रूप से संगीत की अवैध नकली बना रहे हैं और संगीत के रचनात्मक समाज को क्षति पहुंचा रहे हैं। मुझे आशा है कि आप इसके बारे में जागरूक हैं। हमेशा कोशिश करें कि कलाकार के मेहनत का सम्मान और समर्थन करें।';

  @override
  String get download_ip_ban_warning =>
      'बाहरी डाउनलोड अनुरोधों के कारण आपका आईपी YouTube पर अधिक से अधिक ब्लॉक हो सकता है। आईपी ब्लॉक का अर्थ है कि आप उसी आईपी उपकरण से कम से कम 2-3 महीनों तक YouTube का उपयोग नहीं कर सकेंगे (यदि आप लॉग इन हैं तो भी)। और स्पोट्यूब किसी भी जिम्मेदारी को नहीं उठाता है अगर ऐसा कभी होता है।';

  @override
  String get by_clicking_accept_terms =>
      '\'स्वीकार\' पर क्लिक करके आप निम्नलिखित शर्तों से सहमत होते हैं:';

  @override
  String get download_agreement_1 =>
      'मुझे पता है कि मैं संगीत की अवैध नकली बना रहा हूं। मैं बुरा हूं';

  @override
  String get download_agreement_2 =>
      'मैं कलाकार का समर्थन करूंगा जहां भी मुझे संभव हो और मैं केवल इसल  िए ऐसा कर रहा हूं क्योंकि मेरे पास उनकी कला खरीदने के लिए पैसे नहीं हैं।';

  @override
  String get download_agreement_3 =>
      'मैं पूरी तरह से जागरूक हूं कि मेरा आईपी YouTube पर ब्लॉक हो सकता है और मैं स्पोट्यूब या उसके मालिकों / सहयोगियों को किसी भी दुर्घटना के लिए जिम्मेदार नहीं मानता।';

  @override
  String get decline => 'इनकार करें';

  @override
  String get accept => 'स्वीकार करें';

  @override
  String get details => 'विवरण';

  @override
  String get youtube => 'YouTube';

  @override
  String get channel => 'चैनल';

  @override
  String get likes => 'पसंद';

  @override
  String get dislikes => 'अप्रिय';

  @override
  String get views => 'दृश्य';

  @override
  String get streamUrl => 'स्ट्रीम URL';

  @override
  String get stop => 'रोकें';

  @override
  String get sort_newest => 'नवीनतम जोड़े गए के अनुसार क्रमबद्ध करें';

  @override
  String get sort_oldest => 'सबसे पुराने जोड़े गए के अनुसार क्रमबद्ध करें';

  @override
  String get sleep_timer => 'स्लीप टाइमर';

  @override
  String mins(Object minutes) {
    return '$minutes मिनट';
  }

  @override
  String hours(Object hours) {
    return '$hours घंटे';
  }

  @override
  String hour(Object hours) {
    return '$hours घंटा';
  }

  @override
  String get custom_hours => 'कस्टम घंटे';

  @override
  String get logs => 'लॉग';

  @override
  String get developers => 'डेवलपर्स';

  @override
  String get not_logged_in => 'आप लॉग इन नहीं हैं';

  @override
  String get search_mode => 'खोज मोड';

  @override
  String get audio_source => 'ऑडियो स्रोत';

  @override
  String get ok => 'ठीक है';

  @override
  String get failed_to_encrypt => 'एन्क्रिप्ट करने में विफल रहा';

  @override
  String get encryption_failed_warning =>
      'Spotube आपके डेटा को सुरक्षित रूप से स्टोर करने के लिए एन्क्रिप्शन का उपयोग करता है। लेकिन इसमें विफल रहा। इसलिए, यह असुरक्षित स्टोरेज पर फॉलबैक करेगा\nयदि आप Linux का उपयोग कर रहे हैं, तो कृपया सुनिश्चित करें कि आपके पास gnome-keyring, kde-wallet, keepassxc आदि जैसी कोई सीक्रेट-सर्विस इंस्टॉल की गई है';

  @override
  String get querying_info => 'जानकारी प्राप्त करना';

  @override
  String get piped_api_down => 'पाइप्ड एपीआई डाउन है';

  @override
  String piped_down_error_instructions(Object pipedInstance) {
    return 'पाइप्ड इंस्टेंस $pipedInstance वर्तमान में डाउन है\n\nइंस्टेंस बदलें या \'एपीआई प्रकार\' को आधिकृत YouTube एपीआई में बदलें\n\nपरिवर्तन के बाद ऐप को फिर से चालने की सुनिश्चित करें';
  }

  @override
  String get you_are_offline => 'आप वर्तमान में ऑफ़लाइन हैं';

  @override
  String get connection_restored => 'आपका इंटरनेट कनेक्शन बहाल हो गया है';

  @override
  String get use_system_title_bar => 'सिस्टम शीर्षक पट्टी का उपयोग करें';

  @override
  String get crunching_results => 'परिणाम को प्रसंस्कृत किया जा रहा है...';

  @override
  String get search_to_get_results => 'परिणाम प्राप्त करने के लिए खोजें';

  @override
  String get use_amoled_mode => 'AMOLED मोड का उपयोग करें';

  @override
  String get pitch_dark_theme => 'पिच ब्लैक डार्ट थीम';

  @override
  String get normalize_audio => 'ऑडियो को सामान्य करें';

  @override
  String get equalizer => 'Equalizer';

  @override
  String get audio_settings => 'Audio settings';

  @override
  String get equalizer_description =>
      'Adjust the balance of bass, midrange and treble.';

  @override
  String get equalizer_enable => 'Enable equalizer';

  @override
  String get equalizer_enable_description =>
      'Applies to music and radio playback.';

  @override
  String get equalizer_bypassed => 'Bypassed';

  @override
  String get equalizer_drag_hint =>
      'Drag a band to shape the sound. Double-click a band to reset it.';

  @override
  String get equalizer_preset => 'Preset';

  @override
  String get equalizer_preset_flat => 'Flat';

  @override
  String get equalizer_preset_bass_boost => 'Bass boost';

  @override
  String get equalizer_preset_treble_boost => 'Treble boost';

  @override
  String get equalizer_preset_vocal => 'Vocal';

  @override
  String get equalizer_preset_rock => 'Rock';

  @override
  String get equalizer_preset_electronic => 'Electronic';

  @override
  String get equalizer_preset_custom => 'Custom';

  @override
  String get equalizer_reset => 'Reset to flat';

  @override
  String get equalizer_reset_description => 'Sets every band back to 0 dB.';

  @override
  String get equalizer_volume => 'Volume';

  @override
  String get equalizer_loudness => 'Loudness';

  @override
  String get equalizer_virtual_surround => 'Virtual surround';

  @override
  String get equalizer_mono => 'Mono audio';

  @override
  String get equalizer_visualizer => 'Visualizer';

  @override
  String get equalizer_saved_sets => 'Saved EQ sets';

  @override
  String get equalizer_saved_sets_name => 'Set name';

  @override
  String get equalizer_saved_sets_save => 'Save set';

  @override
  String get equalizer_saved_sets_none =>
      'No saved sets yet. Adjust the bands, then save them under a name.';

  @override
  String get equalizer_saved_sets_load => 'Load set';

  @override
  String get equalizer_saved_sets_delete => 'Delete set';

  @override
  String get equalizer_visualizer_live => 'Live';

  @override
  String get equalizer_visualizer_unavailable => 'Audio capture unavailable';

  @override
  String get change_cover => 'कवर बदलें';

  @override
  String get add_cover => 'कवर जोड़ें';

  @override
  String get restore_defaults => 'डिफ़ॉल्ट सेटिंग्स को बहाल करें';

  @override
  String get download_music_format => 'संगीत डाउनलोड प्रारूप';

  @override
  String get streaming_music_format => 'संगीत स्ट्रीमिंग प्रारूप';

  @override
  String get download_music_quality => 'संगीत डाउनलोड गुणवत्ता';

  @override
  String get streaming_music_quality => 'संगीत स्ट्रीमिंग गुणवत्ता';

  @override
  String get login_with_lastfm => 'Last.fm से लॉगिन करें';

  @override
  String get connect => 'कनेक्ट करें';

  @override
  String get disconnect_lastfm => 'Last.fm से डिस्कनेक्ट करें';

  @override
  String get disconnect => 'डिस्कनेक्ट करें';

  @override
  String get username => 'उपयोगकर्ता नाम';

  @override
  String get password => 'पासवर्ड';

  @override
  String get login => 'लॉग इन करें';

  @override
  String get login_with_your_lastfm => 'अपने Last.fm अकाउंट से लॉगिन करें';

  @override
  String get scrobble_to_lastfm => 'Last.fm पर स्क्रॉबल करें';

  @override
  String get go_to_album => 'एल्बम पर जाएं';

  @override
  String get discord_rich_presence => 'डिस्कॉर्ड रिच प्रेजेंस';

  @override
  String get browse_all => 'सभी को ब्राउज़ करें';

  @override
  String get genres => 'शैलियाँ';

  @override
  String get explore_genres => 'शैलियों का अन्वेषण करें';

  @override
  String get friends => 'दोस्त';

  @override
  String get no_lyrics_available =>
      'क्षमा करें, इस ट्रैक के लिए गाने नहीं मिल सके';

  @override
  String get start_a_radio => 'रेडियो शुरू करें';

  @override
  String get how_to_start_radio => 'रेडियो कैसे शुरू करना चाहते हैं?';

  @override
  String get replace_queue_question =>
      'क्या आप वर्तमान कतार को बदलना चाहते हैं या इसे जोड़ना चाहते हैं?';

  @override
  String get endless_playback => 'अंतहीन प्लेबैक';

  @override
  String get delete_playlist => 'प्लेलिस्ट हटाएं';

  @override
  String get delete_playlist_confirmation =>
      'क्या आप वाकई इस प्लेलिस्ट को हटाना चाहते हैं?';

  @override
  String get local_tracks => 'स्थानीय ट्रैक्स';

  @override
  String get local_tab => 'स्थानीय';

  @override
  String get song_link => 'गाने का लिंक';

  @override
  String get skip_this_nonsense => 'इस माया को छोड़ें';

  @override
  String get freedom_of_music => '“संगीत की स्वतंत्रता”';

  @override
  String get freedom_of_music_palm => '“हाथ में संगीत की स्वतंत्रता”';

  @override
  String get get_started => 'आइए शुरू करें';

  @override
  String get youtube_source_description =>
      'सिफारिश किया गया और सबसे अच्छा काम करता है।';

  @override
  String get piped_source_description =>
      'मुफ्त महसूस कर रहे हैं? YouTube के समान लेकिन काफी अधिक मुफ्त।';

  @override
  String get jiosaavn_source_description =>
      'दक्षिण एशियाई क्षेत्र के लिए सर्वोत्तम।';

  @override
  String get invidious_source_description =>
      'पाइप्ड के समान, लेकिन अधिक उपलब्धता के साथ';

  @override
  String highest_quality(Object quality) {
    return 'सर्वोत्तम गुणवत्ता: $quality';
  }

  @override
  String get select_audio_source => 'ऑडियो स्रोत चुनें';

  @override
  String get endless_playback_description =>
      'क्रमबद्ध कतार के अंत में नए गाने स्वचालित रूप से जोड़ें';

  @override
  String get choose_your_region => 'अपना क्षेत्र चुनें';

  @override
  String get choose_your_region_description =>
      'यह Spotube को आपके स्थान के लिए सही सामग्री दिखाने में मदद करेगा।';

  @override
  String get choose_your_language => 'अपनी भाषा चुनें';

  @override
  String get help_project_grow => 'इस परियोजना को बढ़ावा दें';

  @override
  String get help_project_grow_description =>
      'Spotube एक ओपन सोर्स परियोजना है। आप इस परियोजना को योगदान देकर, बग रिपोर्ट करके या नई विशेषताओं का सुझाव देकर इस परियोजना को बढ़ा सकते हैं।';

  @override
  String get contribute_on_github => 'GitHub पर योगदान करें';

  @override
  String get donate_on_open_collective => 'ओपन कलेक्टिव पर दान करें';

  @override
  String get browse_anonymously => 'बिना नाम के ब्राउज़ करें';

  @override
  String get enable_connect => 'कनेक्ट सक्षम करें';

  @override
  String get enable_connect_description =>
      'अन्य उपकरणों से Spotube को नियंत्रित करें';

  @override
  String get devices => 'उपकरण';

  @override
  String get select => 'चयन करें';

  @override
  String connect_client_alert(Object client) {
    return 'आप $client द्वारा नियंत्रित हो रहे हैं';
  }

  @override
  String get this_device => 'यह उपकरण';

  @override
  String get remote => 'रिमोट';

  @override
  String get stats => 'आंकड़े';

  @override
  String and_n_more(Object count) {
    return 'और $count और';
  }

  @override
  String get recently_played => 'हाल ही में खेले गए';

  @override
  String get recent_searches => 'Recent searches';

  @override
  String get from_your_library => 'From your library';

  @override
  String see_all_results_for(Object term) {
    return 'See all results for \"$term\"';
  }

  @override
  String get browse_more => 'अधिक ब्राउज़ करें';

  @override
  String get no_title => 'कोई शीर्षक नहीं';

  @override
  String get not_playing => 'नहीं चल रहा';

  @override
  String get epic_failure => 'महान असफलता!';

  @override
  String added_num_tracks_to_queue(Object tracks_length) {
    return '$tracks_length ट्रैक्स कतार में जोड़े गए';
  }

  @override
  String get spotube_has_an_update => 'Spotube में एक अपडेट है';

  @override
  String get download_now => 'अभी डाउनलोड करें';

  @override
  String nightly_version(Object nightlyBuildNum) {
    return 'Spotube Nightly $nightlyBuildNum जारी किया गया है';
  }

  @override
  String release_version(Object version) {
    return 'Spotube v$version जारी किया गया है';
  }

  @override
  String get read_the_latest => 'नवीनतम पढ़ें';

  @override
  String get release_notes => 'रिलीज़ नोट्स';

  @override
  String get pick_color_scheme => 'रंग योजना चुनें';

  @override
  String get save => 'सहेजें';

  @override
  String get choose_the_device => 'उपकरण चुनें:';

  @override
  String get multiple_device_connected =>
      'कई उपकरण जुड़े हुए हैं।\nउस उपकरण को चुनें जिस पर आप यह क्रिया करना चाहते हैं';

  @override
  String get nothing_found => 'कुछ भी नहीं मिला';

  @override
  String get the_box_is_empty => 'बॉक्स खाली है';

  @override
  String get top_artists => 'शीर्ष कलाकार';

  @override
  String get top_albums => 'शीर्ष एल्बम';

  @override
  String get this_week => 'इस हफ्ते';

  @override
  String get this_month => 'इस महीने';

  @override
  String get last_6_months => 'पिछले 6 महीने';

  @override
  String get this_year => 'इस साल';

  @override
  String get last_2_years => 'पिछले 2 साल';

  @override
  String get all_time => 'सभी समय';

  @override
  String powered_by_provider(Object providerName) {
    return '$providerName द्वारा संचालित';
  }

  @override
  String get email => 'ईमेल';

  @override
  String get profile_followers => 'अनुयायी';

  @override
  String get birthday => 'जन्मदिन';

  @override
  String get subscription => 'सदस्यता';

  @override
  String get not_born => 'अभी पैदा नहीं हुआ';

  @override
  String get hacker => 'हैकर';

  @override
  String get profile => 'प्रोफ़ाइल';

  @override
  String get no_name => 'कोई नाम नहीं';

  @override
  String get edit => 'संपादित करें';

  @override
  String get user_profile => 'उपयोगकर्ता प्रोफ़ाइल';

  @override
  String count_plays(Object count) {
    return '$count प्ले';
  }

  @override
  String get streaming_fees_hypothetical =>
      '*Spotify की प्रति स्ट्रीम भुगतान के आधार पर\n\$0.003 से \$0.005 तक गणना की गई है। यह एक काल्पनिक\nगणना है जो उपयोगकर्ता को यह जानकारी देती है कि वे कितना भुगतान\nकरते यदि वे Spotify पर गाने सुनते।';

  @override
  String get minutes_listened => 'सुनिएका मिनेटहरू';

  @override
  String get streamed_songs => 'स्ट्रीम गरिएका गीतहरू';

  @override
  String count_streams(Object count) {
    return '$count स्ट्रिम';
  }

  @override
  String get owned_by_you => 'तपाईंले स्वामित्व गरेको';

  @override
  String copied_shareurl_to_clipboard(Object shareUrl) {
    return '$shareUrl क्लिपबोर्डमा कपी गरियो';
  }

  @override
  String get hipotetical_calculation =>
      '*यह औसत ऑनलाइन संगीत स्ट्रीमिंग प्लेटफ़ॉर्म के प्रति स्ट्रीम भुगतान (\$0.003 से \$0.005) के आधार पर गणना की गई है। यह एक काल्पनिक गणना है जो उपयोगकर्ता को यह जानकारी देने के लिए है कि यदि वे विभिन्न संगीत स्ट्रीमिंग प्लेटफ़ॉर्म पर अपने गाने सुनते हैं तो उन्होंने कलाकारों को कितना भुगतान किया होगा।';

  @override
  String count_mins(Object minutes) {
    return '$minutes मिनट';
  }

  @override
  String get summary_minutes => 'मिनट';

  @override
  String get summary_listened_to_music => 'सुनी गई संगीत';

  @override
  String get summary_songs => 'गाने';

  @override
  String get summary_streamed_overall => 'कुल स्ट्रीम';

  @override
  String get summary_owed_to_artists => 'कलाकारों को देनदार\nइस महीने';

  @override
  String get summary_artists => 'कलाकार';

  @override
  String get summary_music_reached_you => 'संगीत आपके पास पहुंच गया';

  @override
  String get summary_full_albums => 'पूरा एल्बम';

  @override
  String get summary_got_your_love => 'आपका प्यार मिला';

  @override
  String get summary_playlists => 'प्लेलिस्ट';

  @override
  String get summary_were_on_repeat => 'दोहराया गया';

  @override
  String total_money(Object money) {
    return 'कुल $money';
  }

  @override
  String get webview_not_found => 'वेबव्यू नहीं मिला';

  @override
  String get webview_not_found_description =>
      'आपके डिवाइस पर वेबव्यू रनटाइम इंस्टॉल नहीं है।\nअगर इंस्टॉल है, तो सुनिश्चित करें कि यह environment PATH में है\n\nइंस्टॉल करने के बाद, ऐप को पुनः शुरू करें';

  @override
  String get unsupported_platform => 'असमर्थित प्लेटफार्म';

  @override
  String get cache_music => 'संगीत को कैश करें';

  @override
  String get auto_download_quality => 'Auto download quality';

  @override
  String get auto_download_quality_description =>
      'When enabled, downloads use the best available quality instead of requiring the selected format/quality.';

  @override
  String get source_priority => 'Source priority';

  @override
  String get source_priority_description =>
      'Order determines which audio source (engine or plugin) is tried first. Reorder to change priority; empty entries fall back to defaults.';

  @override
  String get player_position => 'Player position';

  @override
  String get player_position_description =>
      'Full width stretches the player bar across the whole window. Docked stops it at the sidebar so the sidebar runs full height.';

  @override
  String get player_visualizer => 'Player visualizer';

  @override
  String get player_visualizer_description =>
      'Show a live audio spectrum behind the bottom bar controls. Available where audio capture is supported; nothing is shown otherwise.';

  @override
  String get player_visualizer_style => 'Visualizer style';

  @override
  String get player_visualizer_brightness => 'Brightness';

  @override
  String get player_visualizer_brightness_description =>
      'How strongly the live spectrum paints over the player bar.';

  @override
  String get player_visualizer_brightness_reset => 'Use theme default';

  @override
  String get player_visualizer_fade => 'Bottom fade';

  @override
  String get player_visualizer_fade_description =>
      'Black gradient over the spectrum in the bottom bar. Type a value from 0 to 1 in 0.1 steps and press Enter: 0 removes the gradient, 1 is the full default.';

  @override
  String get player_visualizer_fade_reset => 'Use default fade';

  @override
  String get player_visualizer_fade_invalid => 'Enter a number from 0 to 1.';

  @override
  String get player_visualizer_fade_hint => '0.0 – 1.0';

  @override
  String get player_visualizer_style_bars => 'Bars';

  @override
  String get player_visualizer_style_mirrored => 'Mirrored';

  @override
  String get player_visualizer_style_wave => 'Wave';

  @override
  String get player_visualizer_style_area => 'Area';

  @override
  String get player_visualizer_style_capsules => 'Capsules';

  @override
  String get player_visualizer_style_blocks => 'Blocks';

  @override
  String get player_visualizer_style_dots => 'Dots';

  @override
  String get player_visualizer_style_peak_ladder => 'Peak ladder';

  @override
  String get player_visualizer_style_ridgelines => 'Ridgelines';

  @override
  String get player_visualizer_style_glow => 'Glow';

  @override
  String get player_visualizer_style_ribbon => 'Ribbon';

  @override
  String get player_visualizer_style_skyline => 'Skyline';

  @override
  String get player_visualizer_style_strings => 'Strings';

  @override
  String get player_visualizer_style_aurora => 'Aurora';

  @override
  String get player_visualizer_style_spectrogram => 'Spectrogram';

  @override
  String get player_visualizer_style_meters => 'Meters';

  @override
  String get player_visualizer_style_diamonds => 'Diamonds';

  @override
  String get player_dock_full_width => 'Full width';

  @override
  String get player_dock_docked => 'Docked';

  @override
  String get automatic_vpn => 'Automatic VPN';

  @override
  String get automatic_vpn_description =>
      'Use your existing system VPN connection for the selected activity. Disabled leaves all traffic as before.';

  @override
  String get vpn_disabled => 'Disabled';

  @override
  String get vpn_downloads_only => 'Downloads';

  @override
  String get vpn_playback_only => 'Playback';

  @override
  String get vpn_downloads_and_playback => 'Downloads + playback';

  @override
  String get vpn_connection => 'VPN connection';

  @override
  String get vpn_connection_description =>
      'Which of your system VPN connections Spotube may activate. Authentication stays with the system.';

  @override
  String get vpn_no_connection_selected => 'No connection selected';

  @override
  String get vpn_no_connections_found => 'No system VPN connections found';

  @override
  String get vpn_unsupported =>
      'Automatic VPN is not supported on this platform yet';

  @override
  String get vpn_auto_disconnect => 'Disconnect when done';

  @override
  String get vpn_auto_disconnect_description =>
      'When off, a VPN Spotube started stays connected after downloads finish. Connections you started yourself are never disconnected.';

  @override
  String get vpn_wait_timeout => 'VPN wait timeout';

  @override
  String get vpn_wait_timeout_description =>
      'How long a protected download waits for the VPN before failing. The download pauses instead of switching to the normal connection.';

  @override
  String get vpn_system_connections => 'System connections';

  @override
  String get vpn_system_connections_description =>
      'Connections Spotube may activate and deactivate itself.';

  @override
  String get vpn_active_tunnels => 'Active tunnels (app-managed)';

  @override
  String get vpn_active_tunnels_description =>
      'Tunnels from your VPN app, shared as-is: Spotube waits for and uses the selected tunnel without connecting or disconnecting it.';

  @override
  String get vpn_no_tunnels_found =>
      'No tunnel interfaces found — connect your VPN first.';

  @override
  String get vpn_clear_selection => 'None';

  @override
  String get vpn_tunnel_addresses => 'addresses';

  @override
  String vpn_selected_tunnel(Object name) {
    return 'Tunnel: $name';
  }

  @override
  String get vpn_selected_system => 'System connection';

  @override
  String get sidebar => 'Sidebar';

  @override
  String get sidebar_order => 'Sidebar order';

  @override
  String get sidebar_order_description =>
      'Reorder the Library section of the sidebar. The top navigation stays fixed.';

  @override
  String get playlist_order => 'Playlist order';

  @override
  String get playlist_order_description =>
      'Reorder the Playlists section. This does not change the sidebar order.';

  @override
  String get automatic_downloads => 'Automatic downloads';

  @override
  String get pinned_playlists => 'Pinned playlists';

  @override
  String get pinned_playlists_description =>
      'Playlists pinned under the Library section. Drag to reorder.';

  @override
  String get pinned_stations => 'Pinned stations';

  @override
  String get pinned_stations_description =>
      'Radio stations pinned under the playlists. Drag to reorder.';

  @override
  String get pin_to_sidebar => 'Pin to sidebar';

  @override
  String get unpin_from_sidebar => 'Unpin from sidebar';

  @override
  String get pinned_to_sidebar => 'Pinned to sidebar';

  @override
  String get pinned_to_playlists => 'Pinned to the top';

  @override
  String get reset_sidebar => 'Reset sidebar';

  @override
  String get show_all_playlists => 'Show all playlists';

  @override
  String get open => 'खोलें';

  @override
  String get cache_folder => 'कैश फ़ोल्डर';

  @override
  String get export => 'निर्यात करें';

  @override
  String get clear_cache => 'कैश साफ़ करें';

  @override
  String get clear_cache_confirmation => 'क्या आप कैश साफ़ करना चाहते हैं?';

  @override
  String get export_cache_files => 'कैश फ़ाइलें निर्यात करें';

  @override
  String found_n_files(Object count) {
    return '$count फ़ाइलें मिलीं';
  }

  @override
  String get export_cache_confirmation =>
      'क्या आप इन फ़ाइलों को निर्यात करना चाहते हैं';

  @override
  String exported_n_out_of_m_files(Object files, Object filesExported) {
    return '$filesExported फ़ाइलें निर्यात की गईं $files में से';
  }

  @override
  String get delete_local_library => 'Delete local library';

  @override
  String get delete_all_downloads => 'Delete all downloads';

  @override
  String delete_local_library_confirmation(Object count, Object size) {
    return 'Delete $count downloaded files ($size) from this device and forget every downloaded playlist? Downloads in progress will be canceled. Music in your own library folders, play history, pinned playlists and your Spotify playlists are left alone.';
  }

  @override
  String deleted_local_library(Object count) {
    return 'Deleted $count files';
  }

  @override
  String deleted_local_library_with_failures(Object files, Object undeletable) {
    return 'Removed records, but $undeletable of $files files could not be deleted';
  }

  @override
  String get delete_local_library_nothing_to_delete => 'Nothing to delete';

  @override
  String get undo => 'पूर्ववत करें';

  @override
  String get download_all => 'सभी डाउनलोड करें';

  @override
  String get add_all_to_playlist => 'सभी को प्लेलिस्ट में जोड़ें';

  @override
  String get add_all_to_queue => 'सभी को कतार में जोड़ें';

  @override
  String get play_all_next => 'सभी को अगले खेलने के लिए';

  @override
  String get pause => 'रोकें';

  @override
  String get view_all => 'सभी देखें';

  @override
  String get no_tracks_added_yet =>
      'लगता है आपने अभी तक कोई ट्रैक नहीं जोड़ा है।';

  @override
  String get no_tracks => 'लगता है यहाँ कोई ट्रैक नहीं है।';

  @override
  String get no_tracks_listened_yet => 'लगता है आपने अभी तक कुछ नहीं सुना है।';

  @override
  String get not_following_artists =>
      'आप किसी भी कलाकार को फॉलो नहीं कर रहे हैं।';

  @override
  String get no_favorite_albums_yet =>
      'लगता है आपने अभी तक कोई एल्बम अपनी पसंदीदा सूची में नहीं जोड़ा है।';

  @override
  String get no_logs_found => 'कोई लॉग नहीं मिला';

  @override
  String get youtube_engine => 'YouTube इंजन';

  @override
  String youtube_engine_not_installed_title(Object engine) {
    return '$engine स्थापित नहीं है';
  }

  @override
  String youtube_engine_not_installed_message(Object engine) {
    return '$engine आपके सिस्टम में स्थापित नहीं है।';
  }

  @override
  String youtube_engine_set_path(Object engine) {
    return 'यह सुनिश्चित करें कि यह PATH वेरिएबल में उपलब्ध हो या\nनीचे $engine निष्पादन योग्य फ़ाइल का पूर्ण पथ सेट करें।';
  }

  @override
  String get youtube_engine_unix_issue_message =>
      'macOS/Linux/यूनिक्स जैसे OS में, .zshrc/.bashrc/.bash_profile आदि में पथ सेट करना काम नहीं करेगा।\nआपको पथ को शेल कॉन्फ़िगरेशन फ़ाइल में सेट करना होगा।';

  @override
  String youtube_engine_android_issue_message(Object engine) {
    return 'Android has no official $engine build: it is a Python program and Android ships no Python.\nTo use it here, put a working $engine (with the Python it needs) in a directory this app can execute — /data/local/tmp or the app\'s own files folder — and set the absolute path below. The file also needs its execute bit set.';
  }

  @override
  String get download => 'डाउनलोड करें';

  @override
  String get file_not_found => 'फाइल नहीं मिली';

  @override
  String get custom => 'कस्टम';

  @override
  String get add_custom_url => 'कस्टम URL जोड़ें';

  @override
  String get edit_port => 'पोर्ट संपादित करें';

  @override
  String get port_helper_msg =>
      'डिफ़ॉल्ट -1 है जो यादृच्छिक संख्या को दर्शाता है। यदि आपने फ़ायरवॉल कॉन्फ़िगर किया है, तो इसे सेट करना अनुशंसित है।';

  @override
  String connect_request(Object client) {
    return '$client को कनेक्ट करने की अनुमति दें?';
  }

  @override
  String get connection_request_denied =>
      'कनेक्शन अस्वीकृत। उपयोगकर्ता ने पहुंच अस्वीकृत कर दी।';

  @override
  String get an_error_occurred => 'एक त्रुटि हुई';

  @override
  String get rate_limited_please_retry =>
      'Spotify rate limit reached. Wait about a minute and try again.';

  @override
  String get spotify_login_expired =>
      'Spotify rejected this login. Re-authenticate in Settings > Metadata plugins, then try again.';

  @override
  String get copy_to_clipboard => 'क्लिपबोर्ड पर कॉपी करें';

  @override
  String get copy_stream_url => 'Copy stream URL';

  @override
  String get open_homepage => 'Open homepage';

  @override
  String get view_logs => 'लॉग देखें';

  @override
  String get retry => 'पुनः प्रयास करें';

  @override
  String get no_default_metadata_provider_selected =>
      'आपने कोई डिफ़ॉल्ट मेटाडेटा प्रदाता सेट नहीं किया है';

  @override
  String get manage_metadata_providers => 'मेटाडेटा प्रदाताओं को प्रबंधित करें';

  @override
  String get open_link_in_browser => 'ब्राउज़र में लिंक खोलें?';

  @override
  String get do_you_want_to_open_the_following_link =>
      'क्या आप निम्नलिखित लिंक खोलना चाहते हैं';

  @override
  String get unsafe_url_warning =>
      'अविश्वसनीय स्रोतों से लिंक खोलना असुरक्षित हो सकता है। सावधान रहें!\nआप लिंक को अपने क्लिपबोर्ड पर भी कॉपी कर सकते हैं।';

  @override
  String get copy_link => 'लिंक कॉपी करें';

  @override
  String get building_your_timeline =>
      'आपकी सुनने की आदतों के आधार पर आपकी टाइमलाइन बनाई जा रही है...';

  @override
  String get official => 'आधिकारिक';

  @override
  String author_name(Object author) {
    return 'लेखक: $author';
  }

  @override
  String get third_party => 'तृतीय-पक्ष';

  @override
  String get plugin_requires_authentication =>
      'प्लगइन को प्रमाणीकरण की आवश्यकता है';

  @override
  String get update_available => 'अपडेट उपलब्ध है';

  @override
  String get supports_scrobbling => 'स्क्रॉबलिंग का समर्थन करता है';

  @override
  String get plugin_scrobbling_info =>
      'यह प्लगइन आपके सुनने के इतिहास को उत्पन्न करने के लिए आपके संगीत को स्क्रॉबल करता है।';

  @override
  String get default_metadata_source => 'डिफ़ॉल्ट मेटाडेटा स्रोत';

  @override
  String get set_default_metadata_source => 'डिफ़ॉल्ट मेटाडेटा स्रोत सेट करें';

  @override
  String get default_audio_source => 'डिफ़ॉल्ट ऑडियो स्रोत';

  @override
  String get set_default_audio_source => 'डिफ़ॉल्ट ऑडियो स्रोत सेट करें';

  @override
  String get default_theme => 'Default theme';

  @override
  String get set_default_theme => 'Set default theme';

  @override
  String get set_default => 'डिफ़ॉल्ट सेट करें';

  @override
  String get support => 'समर्थन';

  @override
  String get support_plugin_development => 'प्लगइन विकास का समर्थन करें';

  @override
  String can_access_name_api(Object name) {
    return '- **$name** API तक पहुंच सकता है';
  }

  @override
  String get do_you_want_to_install_this_plugin =>
      'क्या आप इस प्लगइन को स्थापित करना चाहते हैं?';

  @override
  String get third_party_plugin_warning =>
      'यह प्लगइन एक तृतीय-पक्ष रिपॉजिटरी से है। कृपया सुनिश्चित करें कि आप इसे स्थापित करने से पहले स्रोत पर भरोसा करते हैं।';

  @override
  String get author => 'लेखक';

  @override
  String get this_plugin_can_do_following => 'यह प्लगइन निम्नलिखित कर सकता है';

  @override
  String get theme_contract_too_old =>
      'This theme was built for an older interface contract. Its colors apply, but its custom layout is not loaded. Install a v4 theme to get it back.';

  @override
  String get install => 'स्थापित करें';

  @override
  String get install_a_metadata_provider => 'एक मेटाडेटा प्रदाता स्थापित करें';

  @override
  String get no_tracks_playing => 'वर्तमान में कोई ट्रैक नहीं चल रहा है';

  @override
  String get synced_lyrics_not_available =>
      'इस गाने के लिए सिंक्रनाइज़ किए गए बोल उपलब्ध नहीं हैं। कृपया';

  @override
  String get plain_lyrics => 'सादे बोल';

  @override
  String get tab_instead => 'टैब का उपयोग करें।';

  @override
  String get disclaimer => 'अस्वीकरण';

  @override
  String get third_party_plugin_dmca_notice =>
      'स्पॉट्यूब टीम किसी भी \"तृतीय-पक्ष\" प्लगइन के लिए कोई जिम्मेदारी (कानूनी सहित) नहीं लेती है।\nकृपया उन्हें अपने जोखिम पर उपयोग करें। किसी भी बग/समस्या के लिए, कृपया उन्हें प्लगइन रिपॉजिटरी को रिपोर्ट करें।\n\nयदि कोई \"तृतीय-पक्ष\" प्लगइन किसी सेवा/कानूनी इकाई के ToS/DMCA को तोड़ रहा है, तो कृपया \"तृतीय-पक्ष\" प्लगइन लेखक या होस्टिंग प्लेटफ़ॉर्म जैसे GitHub/Codeberg से कार्रवाई करने के लिए कहें। ऊपर सूचीबद्ध (\"तृतीय-पक्ष\" लेबल वाले) सभी सार्वजनिक/समुदाय-द्वारा-रखरखाव किए गए प्लगइन हैं। हम उन्हें क्यूरेट नहीं कर रहे हैं, इसलिए हम उन पर कोई कार्रवाई नहीं कर सकते हैं।\n\n';

  @override
  String get input_does_not_match_format =>
      'इनपुट आवश्यक प्रारूप से मेल नहीं खाता है';

  @override
  String get plugins => 'प्लगइन्स';

  @override
  String get paste_plugin_download_url =>
      'डाउनलोड यूआरएल या गिटहब/कोडबर्ग रेपो यूआरएल या .smplug फ़ाइल का सीधा लिंक पेस्ट करें';

  @override
  String get download_and_install_plugin_from_url =>
      'यूआरएल से प्लगइन डाउनलोड और स्थापित करें';

  @override
  String failed_to_add_plugin_error(Object error) {
    return 'प्लगइन जोड़ने में विफल: $error';
  }

  @override
  String get upload_plugin_from_file => 'फ़ाइल से प्लगइन अपलोड करें';

  @override
  String get delete_plugin => 'Delete plugin';

  @override
  String delete_plugin_confirmation(Object name) {
    return 'Delete $name? Its files and everything it stored through its own settings go with it, and installing it again is the only way back.';
  }

  @override
  String get installed => 'स्थापित';

  @override
  String get available_plugins => 'उपलब्ध प्लगइन';

  @override
  String get configure_plugins =>
      'अपने स्वयं के मेटाडेटा प्रदाता और ऑडियो स्रोत प्लगइन्स कॉन्फ़िगर करें';

  @override
  String get audio_scrobblers => 'ऑडियो स्क्रॉबलर्स';

  @override
  String get scrobbling => 'स्क्रॉबलिंग';

  @override
  String get source => 'स्रोत: ';

  @override
  String get uncompressed => 'असंपीड़ित';

  @override
  String get dab_music_source_description =>
      'ऑडियोफाइलों के लिए। उच्च-गुणवत्ता/बिना हानि वाले ऑडियो स्ट्रीम प्रदान करता है। सटीक ISRC आधारित ट्रैक मिलान।';

  @override
  String get warning => 'Warning';

  @override
  String playlist_library_sync_failed(Object name) {
    return 'The playlist \"$name\" was created, but it could not be added to your Spotify library, so it may not appear on your other devices.';
  }

  @override
  String get rename => 'Rename';

  @override
  String get like => 'Like';

  @override
  String get go_to_artist => 'Go to artist';

  @override
  String get open_folder => 'Open folder';

  @override
  String get remove_download => 'Remove download';

  @override
  String pin_to(String target) {
    return 'Pin to $target';
  }

  @override
  String unpin_from(String target) {
    return 'Unpin from $target';
  }

  @override
  String get pin_to_ellipsis => 'Pin to…';

  @override
  String get context_menu => 'Context menu';

  @override
  String get context_menu_description =>
      'Choose which actions appear when you right-click or long-press an item, and in what order.';

  @override
  String get context_menu_target => 'Target';

  @override
  String get context_menu_track => 'Track';

  @override
  String get context_menu_radio => 'Radio';

  @override
  String get context_menu_actions => 'Actions';

  @override
  String get context_menu_show_icons => 'Show icons';

  @override
  String get context_menu_confirm_destructive => 'Confirm destructive actions';

  @override
  String get context_menu_reset_target => 'Reset this target';

  @override
  String get context_menu_reset_all => 'Reset all';

  @override
  String get context_menu_hidden_pin_targets => 'Pin targets';

  @override
  String get theme_settings => 'Theme settings';

  @override
  String get theme_settings_description =>
      'Preferences the active theme exposes';

  @override
  String get theme_settings_empty => 'This theme does not expose any settings.';

  @override
  String get theme_settings_reset => 'Reset';

  @override
  String get audio_bass => 'Bass';

  @override
  String get audio_crossfade => 'Crossfade';

  @override
  String audio_gain_db(Object value) {
    return '$value dB';
  }

  @override
  String audio_seconds(Object value) {
    return '$value seconds';
  }

  @override
  String get shortcut_clear_theme => 'Clear theme shortcut';

  @override
  String get shortcut_clear_theme_description =>
      'Unselects the active theme and returns to the built-in shell. The theme stays installed.';

  @override
  String get shortcut_press_keys => 'Press keys…';

  @override
  String get shortcut_hold_modifier =>
      'Hold Ctrl, Shift, Alt or Super and press a key';
}
