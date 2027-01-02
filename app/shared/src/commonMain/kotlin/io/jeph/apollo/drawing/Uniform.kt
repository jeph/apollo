package io.jeph.apollo.drawing

/**
 * A value for a shader. Android sets it by its [key]. Flutter's shaders read all of their values
 * from one array. There, it has [count] groups of [size] floats from [offset] on, and each group
 * starts 4 floats after the one before.
 */
interface Uniform {
    val key: String
    val offset: Int
    val size: Int
    val count: Int
}
