@file:OptIn(ExperimentalNativeApi::class)

package io.jeph.apollo.dart

import io.jeph.apollo.assistant.MAX_EDGE
import kotlin.experimental.ExperimentalNativeApi

@CName("apollo_picture_edge")
fun longestPictureEdge(): Int = MAX_EDGE
