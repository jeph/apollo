package io.jeph.apollo.agent

import android.content.Context
import io.jeph.apollo.assistant.BubbleMemory

private const val AGENT_NAME = "apollo.agent_name"
private const val DEFAULT_AGENT_NAME = "Apollo"

/** What the user calls the agent. The app itself is always called Apollo. */
internal val Context.agentName: String
    get() = getSharedPreferences(BubbleMemory.FILE, Context.MODE_PRIVATE)
        .getString(AGENT_NAME, null) ?: DEFAULT_AGENT_NAME
