package vn.navi

import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import vn.navi.features.search.NavIntentParser
import vn.navi.features.search.ParsedNavIntent

class MainActivity : ComponentActivity() {
    private var incomingIntentState by mutableStateOf<ParsedNavIntent>(ParsedNavIntent.None)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = application as NaviApp
        if (savedInstanceState == null) {
            val parser = NavIntentParser(app.coreGateway, app.errorCatalog)
            incomingIntentState = parseAndroidIntent(parser, intent)
        }
        val offline = !isNetworkConnected()

        setContent {
            MaterialTheme(colorScheme = darkColorScheme()) {
                Surface(modifier = Modifier.fillMaxSize().safeDrawingPadding()) {
                    NaviShellRoot(
                        app = app,
                        initialOffline = offline,
                        incomingIntent = incomingIntentState,
                        onConsumeIntent = { incomingIntentState = ParsedNavIntent.None },
                    )
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val app = application as NaviApp
        val parser = NavIntentParser(app.coreGateway, app.errorCatalog)
        incomingIntentState = parseAndroidIntent(parser, intent)
    }

    private fun parseAndroidIntent(parser: NavIntentParser, intent: Intent?): ParsedNavIntent {
        if (intent == null) return ParsedNavIntent.None
        return parser.parse(
            action = intent.action,
            dataUri = intent.dataString,
            sharedText = intent.getStringExtra(Intent.EXTRA_TEXT),
        )
    }

    private fun isNetworkConnected(): Boolean = runCatching {
        val cm = getSystemService(ConnectivityManager::class.java) ?: return false
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }.getOrDefault(false)
}
